import { util } from '@kit.ArkTS'
import { PairingLink } from '../model/PairingLink'
import { RemoteState, ThreadEvent, ThreadLedger, MessageAction, Page, generate, listThreads, modelList } from '../model/RemoteState'
import { RemoteTunnel } from './RemoteTunnel'
import { PairStore } from './PairStore'

interface ChatDefaults { defaultModel?: string }
interface Defaults { chat?: ChatDefaults }

function readDefault(body: string): string {
  const model = (JSON.parse(body) as Defaults).chat?.defaultModel
  return typeof model === 'string' ? model : ''
}

// One paired computer. Each connection and navigation invalidates outstanding callbacks.
export class MobileClient {
  private store = new PairStore()
  private session?: RemoteTunnel
  private state = new RemoteState()
  private ledger?: ThreadLedger
  private epoch = 0
  private navigation = 0
  private retry = -1
  private delay = 1000
  private redraw = -1
  private resync = -1
  private listing = -1
  private ack = -1
  private pending = ''
  private visible = true
  private paired = false
  private saving = false
  private syncing = false
  private retrySync = false
  private selected = ''
  private parents: string[] = []
  private revising: boolean = false
  private defaultModel = ''
  changed: (state: RemoteState) => void = () => {}
  unpaired: () => void = () => {}

  private publish(): void {
    const s = this.state
    if (this.ledger) {
      s.messages = this.ledger.rows()
      s.generating = this.ledger.generating
      s.hasEarlier = this.ledger.offset > 0
    }
    // Do not pass tokens, endpoint URLs or reactive network objects to ArkUI.
    const copy = new RemoteState()
    copy.status = s.status
    copy.name = s.name
    copy.busy = s.busy
    copy.error = s.error
    copy.online = s.online
    copy.paused = s.paused
    copy.projects = s.projects
    copy.threads = s.threads
    copy.models = s.models
    copy.messages = s.messages
    copy.activeId = s.activeId
    copy.title = s.title
    copy.model = s.model
    copy.generating = s.generating
    copy.hasEarlier = s.hasEarlier
    this.changed(copy)
  }

  private release(): void {
    this.epoch++
    this.navigation++
    clearTimeout(this.retry)
    clearTimeout(this.redraw)
    clearTimeout(this.resync)
    clearTimeout(this.listing)
    clearTimeout(this.ack)
    this.redraw = -1
    this.resync = -1
    this.listing = -1
    this.syncing = false
    this.retrySync = false
    const old = this.session
    this.session = undefined
    if (old) {
      old.onDrop = () => {}
      old.close()
    }
    this.state.online = false
    this.state.busy = false
  }

  private failed(): void {
    this.release()
    if (!this.paired || !this.visible || this.state.paused) return
    this.state.status = '连接中断，正在重连…'
    this.state.error = this.pending ? '消息送达未确认，恢复连接后请核对，未自动重发。' : ''
    this.publish()
    this.retry = setTimeout(() => { this.resume() }, this.delay)
    this.delay = Math.min(16000, this.delay * 2)
  }

  hide(): void {
    this.visible = false
    this.release()
  }

  show(): void {
    this.visible = true
    if (!this.state.paused && !this.session && !this.saving) this.resume()
  }

  private async resume(): Promise<void> {
    if (!this.visible || this.state.paused || this.saving) return
    this.release()
    const mark = this.epoch
    let link: PairingLink | undefined = undefined
    try {
      link = await this.store.load()
    } catch {
      if (mark !== this.epoch) return
      this.state.error = '无法访问安全存储，请解锁手机后重试。'
      this.state.status = '配对信息不可用'
      this.publish()
      return
    }
    if (mark !== this.epoch) return
    if (!link) {
      this.paired = false
      this.state = new RemoteState()
      this.ledger = undefined
      this.unpaired()
      return
    }
    this.paired = true
    this.state.status = '正在连接电脑…'
    this.state.error = ''
    this.publish()
    try {
      const session = new RemoteTunnel(link)
      this.session = session
      const name = await session.open()
      if (mark !== this.epoch) return
      this.attach(session, name)
    } catch {
      if (mark === this.epoch) this.failed()
    }
  }

  // The pairing page hands us the already authenticated, still-open tunnel.
  async accept(link: PairingLink, tunnel: RemoteTunnel, name: string): Promise<void> {
    if (this.saving || !this.visible) throw new Error('Cancelled')
    this.release()
    const mark = this.epoch
    this.saving = true
    try {
      await this.store.save(link)
      this.paired = true
      if (mark !== this.epoch || !this.visible) {
        tunnel.close()
        return
      }
      this.state = new RemoteState()
      this.ledger = undefined
      this.session = tunnel
      this.attach(tunnel, name)
    } finally {
      this.saving = false
      if (mark !== this.epoch && this.visible && this.paired) this.show()
    }
  }

  private attach(tunnel: RemoteTunnel, name: string): void {
    this.state.online = true
    this.state.status = '已连接'
    this.state.name = name
    this.state.paused = false
    this.delay = 1000
    tunnel.onDrop = () => { if (this.session === tunnel) this.failed() }
    tunnel.onEvent = (text: string) => {
      if (this.session !== tunnel) return
      try { this.event(JSON.parse(text) as ThreadEvent) } catch { this.schedulePage() }
    }
    if (!tunnel.isOpen()) { this.failed(); return }
    this.publish()
    this.refresh()
  }

  private async refresh(): Promise<void> {
    const tunnel = this.session
    if (!tunnel || !this.state.online) return
    const nav = this.navigation
    this.state.error = ''
    this.state.busy = true
    this.state.status = '正在同步…'
    this.publish()
    try {
      const data = await Promise.all([tunnel.request('/api/threads?fields=list'),
        tunnel.request('/api/workspaces?includeWorktrees=true'), tunnel.request('/api/models').catch(() => '{"data":[]}'),
        tunnel.request('/api/settings').then(readDefault).catch(() => '')])
      if (this.session !== tunnel || nav !== this.navigation) return
      listThreads(data[0], data[1], this.state)
      this.state.models = modelList(data[2])
      this.defaultModel = data[3] || this.state.models[0]?.id || ''
      if (this.ledger) await this.page(false)
    } catch {
      if (this.session === tunnel && nav === this.navigation) this.state.error = '同步失败，请重试。'
    } finally {
      if (this.session === tunnel && nav === this.navigation) {
        this.state.status = '已连接'
        this.state.busy = false
        this.publish()
      }
    }
  }

  private async page(earlier: boolean): Promise<void> {
    const tunnel = this.session
    const ledger = this.ledger
    const nav = this.navigation
    if (!tunnel || !ledger || !this.state.online) return
    if (this.syncing) { this.retrySync = true; return }
    this.syncing = true
    const fence = ledger.fence()
    try {
      const query = earlier ? `before=${encodeURIComponent(ledger.first())}&limit=60` : 'tail=80'
      const body = await tunnel.request(`/api/threads/${encodeURIComponent(ledger.thread)}?${query}`)
      if (this.session !== tunnel || nav !== this.navigation) return
      const snapshot = JSON.parse(body) as Page
      ledger.snapshot(snapshot, fence, earlier, !earlier && this.revising)
      if (!earlier && !ledger.generating) this.revising = false
      this.state.title = snapshot.title || '新会话'
      this.state.model = this.selected || snapshot.model || this.defaultModel
      if (this.pending && ledger.confirmed(this.pending)) this.clearPending()
      if (this.pending && !ledger.generating) this.state.error = '尚未收到电脑端发送确认，请先核对，未自动重发。'
    } catch {
      if (this.session === tunnel && nav === this.navigation) this.state.error = '无法读取会话，请刷新后重试。'
    } finally {
      if (this.session === tunnel && nav === this.navigation) {
        this.syncing = false
        this.state.busy = false
        this.publish()
        if (this.retrySync) { this.retrySync = false; this.schedulePage() }
      }
    }
  }

  private schedulePage(): void {
    if (!this.ledger || this.resync !== -1) return
    this.resync = setTimeout(() => { this.resync = -1; this.page(false) }, 550)
  }

  private clearPending(): void {
    clearTimeout(this.ack)
    this.pending = ''
  }

  private navigate(id: string): void {
    if (!id) this.parents = []
    this.revising = false
    this.navigation++
    this.clearPending()
    this.selected = ''
    this.syncing = false
    this.retrySync = false
    clearTimeout(this.resync)
    this.resync = -1
    this.ledger = id ? new ThreadLedger(id) : undefined
    this.state.activeId = id
    this.state.messages = []
    this.state.title = this.state.threads.find(t => t.id === id)?.title || '新会话'
    this.state.error = ''
    this.state.model = ''
    this.state.generating = false
    this.state.busy = !!id
    this.state.status = id ? '正在读取会话…' : '已连接'
    this.publish()
    if (id) this.page(false)
    else if (this.state.online) this.refresh()
  }

  private event(e: ThreadEvent): void {
    if (!e || !e.data) return
    const ledger = this.ledger
    if (!ledger) {
      if (this.listing < 0 && ['thread_created', 'thread_updated', 'thread_deleted', 'title_generated', 'thread_generating'].includes(e.type)) {
        this.listing = setTimeout(() => {
          this.listing = -1
          if (!this.ledger && !this.state.busy) this.refresh()
        }, 1500)
      }
      return
    }
    if ((e.data.threadId || e.data.id) !== ledger.thread) return
    if (e.type === 'thread_deleted') { this.navigate(''); return }
    if (ledger.event(e) || (this.revising && e.type === 'message_added')) this.schedulePage()
    if (this.pending && ledger.confirmed(this.pending)) this.clearPending()
    if (e.type === 'generation_error') this.state.error = '电脑端生成失败，请检查模型或权限。'
    if (this.redraw < 0) this.redraw = setTimeout(() => { this.redraw = -1; this.publish() }, 65)
  }

  private async forget(): Promise<void> {
    if (this.saving) return
    this.release()
    this.saving = true
    this.state.paused = true
    try {
      await this.store.forget()
      this.paired = false
      this.parents = []
      this.revising = false
      this.clearPending()
      this.ledger = undefined
      this.state = new RemoteState()
      this.unpaired()
    } catch {
      this.state.error = '移除配对失败，请解锁手机后重试。'
      this.publish()
    } finally { this.saving = false }
  }

  async action(kind: string, value: string): Promise<void> {
    if (this.saving) return
    if (kind === 'forget') return this.forget()
    if (kind === 'disconnect') {
      this.release()
      this.state.paused = true
      this.state.status = '已断开'
      this.state.error = ''
      this.publish()
      return
    }
    if (kind === 'reconnect') { this.state.paused = false; return this.resume() }
    if (kind === 'back') return this.navigate(this.state.online ? (this.parents.pop() || '') : '')
    const tunnel = this.session
    if (!tunnel || !this.state.online || this.state.busy) return
    const nav = this.navigation
    const ledger = this.ledger
    try {
      if (kind === 'refresh') return this.refresh()
      if (kind === 'open') return this.navigate(value)
      if (kind === 'create') {
        this.state.busy = true
        this.state.status = '正在新建会话…'
        this.publish()
        const body = JSON.stringify({ title: '新会话', model: this.defaultModel || undefined,
          workspaceId: value || undefined, noProject: value ? undefined : true })
        const created = JSON.parse(await tunnel.request('/api/threads', body)) as Page
        if (this.session !== tunnel || nav !== this.navigation) return
        if (!created.id) throw new Error('Invalid thread')
        this.navigate(created.id)
        return
      }
      if (!ledger) return
      if (kind === 'earlier') {
        if (this.syncing || !ledger.offset || !ledger.first()) return
        this.state.busy = true
        this.state.status = '载入更早消息…'
        this.publish()
        return this.page(true)
      }
      if (kind === 'model' && !ledger.generating && this.state.models.some(m => m.id === value)) {
        this.selected = value
        this.state.model = value
        this.state.busy = true
        this.state.status = '正在切换模型…'
        this.publish()
        try {
          await tunnel.request('/api/threads/' + encodeURIComponent(ledger.thread), JSON.stringify({ model: value, skipUpdatedAt: true }), true)
        } catch {
          if (nav === this.navigation) this.state.error = '电脑未确认模型更改，本次发送仍使用所选模型。'
        }
        if (nav !== this.navigation) return
        this.state.busy = false
        this.state.status = '已连接'
      }
      if (kind === 'branch') {
        const target = JSON.parse(value) as MessageAction
        ledger.target(target)
        this.state.busy = true
        this.state.status = '正在创建分支…'
        this.publish()
        const body = JSON.stringify({ targetMessageId: target.target })
        const result = await tunnel.request(`/api/threads/${encodeURIComponent(ledger.thread)}/branch`, body)
        if (nav !== this.navigation || tunnel !== this.session) return
        const thread = JSON.parse(result) as Page
        if (!thread.id || thread.id === ledger.thread) throw new Error('Branch unavailable')
        this.parents.push(ledger.thread)
        this.navigate(thread.id)
        return
      }
      if (kind === 'retry' || kind === 'edit') {
        if (ledger.generating || this.pending) return
        const target = JSON.parse(value) as MessageAction
        const cmd = ledger.revise(kind, target, this.state.model, Intl.DateTimeFormat().resolvedOptions().timeZone)
        this.state.error = ''
        this.revising = true
        ledger.markGenerating()
        this.publish()
        tunnel.command(cmd)
        clearTimeout(this.ack)
        this.ack = setTimeout(() => {
          if (this.ledger === ledger && this.revising) this.schedulePage()
        }, 10000)
        return
      }
      if ((kind === 'send' || kind === 'reply') && !ledger.generating && value.trim()) {
        const target = kind === 'reply' ? JSON.parse(value) as MessageAction : undefined
        const text = target ? (target.text || '').trim() : value.trim()
        const replyTo = target ? ledger.reply(target) : undefined
        const key = 'optimistic-' + util.generateRandomUUID(true)
        const cmd = generate(ledger.thread, this.state.model, text, key, Intl.DateTimeFormat().resolvedOptions().timeZone, replyTo)
        this.state.error = ''
        this.clearPending()
        this.pending = key
        ledger.optimistic(key, text, replyTo)
        this.publish()
        tunnel.command(cmd)
        this.ack = setTimeout(() => {
          if (this.pending !== key || this.ledger !== ledger) return
          this.state.error = '等待电脑确认，正在核对消息，未自动重发。'
          this.publish()
          this.schedulePage()
        }, 10000)
      }
      if (kind === 'stop' && ledger.generating) {
        const data: Record<string, string> = {}
        data['threadId'] = ledger.thread
        tunnel.command(JSON.stringify({ type: 'stop_generation', data }))
        this.schedulePage()
      }
      this.publish()
    } catch {
      if (nav !== this.navigation) return
      this.state.busy = false
      this.state.error = '操作未确认，请先刷新核对。'
      this.publish()
    }
  }
}
