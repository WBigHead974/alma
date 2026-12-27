export interface RemoteThread { id: string; title: string; projectId: string; preview: string; generating: boolean }
export interface RemoteProject { id: string; name: string }
export interface RemoteModel { id: string; name: string }
export interface RemoteMessage { id: string; role: string; text: string; serverId?: string; editable?: boolean; quote?: string }
export interface ReplyTo { messageId: string; threadId: string; role: string; excerpt: string }
export interface MessageAction { thread: string; target: string; text?: string }
export class RemoteState {
  status: string = '正在连接…'
  online: boolean = false
  busy: boolean = false
  name: string = ''
  error: string = ''
  threads: RemoteThread[] = []
  projects: RemoteProject[] = []
  models: RemoteModel[] = []
  activeId: string = ''
  title: string = ''
  messages: RemoteMessage[] = []
  model: string = ''
  generating: boolean = false
  paused: boolean = false
  hasEarlier: boolean = false
}

interface ThreadMeta { gtdStatus?: string; personalRun?: Object; botLane?: Object; teamChannel?: boolean }
interface Part { type: string; text?: string; filename?: string; toolName?: string }
interface Content { role: string; parts: Part[] }
interface Stamp { replyTo?: ReplyTo; optimisticId?: string; streamSeq?: number; streamEpoch?: string; isCompactionSummary?: boolean }
export interface WireRow { id: string; threadId?: string; message?: Content; metadata?: Stamp }
export interface Page { id: string; title?: string; workspaceId?: string; isGenerating?: boolean; model?: string;
  messages?: WireRow[]; messagesOffset?: number; metadata?: ThreadMeta; updatedAt?: string; lastMessagePreview?: string }
interface Workspace { id: string; name: string; isWorktree?: boolean; parentWorkspaceId?: string; isSession?: boolean }
interface Model { id: string; providerId: string; name?: string; providerName?: string }
interface Models { data: Model[] }
interface Delta { type: string; seq: number; streamEpoch?: string; text?: string; partIndex?: number; part?: Part; updates?: Part }
export interface EventData extends WireRow {
  messageId?: string; deltas?: Delta[]; isGenerating?: boolean; reason?: string; mode?: string; deletedMessageIds?: string[]
}
export interface ThreadEvent { type: string; data: EventData }

function str(value?: string): string { return typeof value === 'string' ? value : '' }
export function listThreads(threadBody: string, projectBody: string, state: RemoteState): void {
  const threads = JSON.parse(threadBody) as Page[]
  const workspaces = JSON.parse(projectBody) as Workspace[]
  if (!Array.isArray(threads) || !Array.isArray(workspaces)) throw new Error('Invalid listing')
  const projects: RemoteProject[] = []
  const parent = new Map<string, string>()
  for (const w of workspaces) {
    if (!w || !str(w.id)) continue
    if (w.isWorktree && w.parentWorkspaceId) parent.set(w.id, w.parentWorkspaceId)
    else if (!w.isSession) projects.push({ id: w.id, name: str(w.name) || '项目' })
  }
  const result: RemoteThread[] = []
  const seen = new Set<string>()
  for (const t of threads) {
    if (!t || !str(t.id) || seen.has(t.id)) continue
    const meta = t.metadata
    if (meta?.botLane || meta?.personalRun || meta?.teamChannel || meta?.gtdStatus === 'archived') continue
    seen.add(t.id)
    const workspace = str(t.workspaceId)
    result.push({ id: t.id, title: str(t.title) || '新会话', projectId: parent.get(workspace) || workspace,
      preview: str(t.lastMessagePreview) || str(t.updatedAt).slice(0, 10), generating: t.isGenerating === true })
  }
  state.projects = projects
  state.threads = result
}

export function modelList(body: string): RemoteModel[] {
  const models = JSON.parse(body) as Models
  const result: RemoteModel[] = []
  for (const m of models.data) {
    if (str(m.providerId) && str(m.id)) result.push({ id: `${m.providerId}:${m.id}`,
      name: `${str(m.name) || m.id} · ${str(m.providerName) || m.providerId}` })
  }
  return result
}

export function generate(threadId: string, model: string, text: string, optimisticId: string, zone: string, replyTo?: ReplyTo): string {
  if (!threadId || !text.trim() || !optimisticId) throw new Error('Incomplete message')
  return JSON.stringify({ type: 'generate_response', data: { threadId, model: model || undefined,
    tools: ['__auto__'], enabledMCPServerIds: [], userMessage: { role: 'user', parts: [{ type: 'text', text }] },
    userMessageMetadata: { optimisticId, sentAtTimeZone: zone, replyTo }, fromQuickChat: false,
    replaceMessageId: null, retryOfMessageId: null } })
}

function excerpt(text: string): string {
  const chars = Array.from(text.trim().replace(/\s+/g, ' '))
  return chars.length > 280 ? chars.slice(0, 279).join('') + '…' : chars.join('')
}

class Entry {
  key: string
  id: string
  role: string
  parts: Part[]
  seq: number
  epoch: string
  live: number = 0
  quote: string = ''
  constructor(row: WireRow) {
    this.key = str(row.metadata?.optimisticId) || row.id
    this.quote = excerpt(str(row.metadata?.replyTo?.excerpt))
    this.id = row.id
    this.role = str(row.message?.role) || 'assistant'
    this.parts = row.message?.parts || []
    this.seq = row.metadata?.streamSeq ?? -1
    this.epoch = str(row.metadata?.streamEpoch)
  }
  render(): RemoteMessage {
    const parts: string[] = []
    for (const p of this.parts) {
      if (p.type === 'text' && str(p.text)) parts.push(str(p.text))
      if (p.type === 'file') parts.push('附件 · ' + (str(p.filename) || '文件'))
      if (p.type === 'dynamic-tool' || p.type?.startsWith('tool-')) parts.push('工具 · ' + (str(p.toolName) || p.type.slice(5)))
    }
    const result: RemoteMessage = { id: this.key, role: this.role, text: parts.join('\n\n') }
    if (!this.id.startsWith('optimistic-')) result.serverId = this.id
    if (this.role === 'user' && this.parts.length === 1 && this.parts[0].type === 'text') result.editable = true
    if (this.quote) result.quote = this.quote
    return result
  }
}

// One ledger per navigation. Live writes win over an older HTTP snapshot.
export class ThreadLedger {
  readonly thread: string
  private order: string[] = []
  private entries = new Map<string, Entry>()
  private dead = new Set<string>()
  private clock = 0
  private generationClock = 0
  generating = false
  offset = 0
  constructor(id: string) { this.thread = id }
  fence(): number { return this.clock }
  first(): string { return this.order[0] || '' }
  confirmed(key: string): boolean { return this.order.some((id: string) => id !== key && this.entries.get(id)?.key === key) }
  rows(): RemoteMessage[] {
    const result: RemoteMessage[] = []
    for (const id of this.order) {
      const r = this.entries.get(id)?.render()
      if (r && r.text) result.push(r)
    }
    return result
  }
  target(action: MessageAction): RemoteMessage {
    const row = this.entries.get(action.target)
    if (action.thread !== this.thread || !row || row.id.startsWith('optimistic-') ||
      !this.order.includes(row.id) || (row.role !== 'user' && row.role !== 'assistant')) {
      throw new Error('Message no longer available')
    }
    return row.render()
  }
  reply(action: MessageAction): ReplyTo {
    const row = this.target(action)
    return { messageId: action.target, threadId: this.thread, role: row.role, excerpt: excerpt(row.text) }
  }
  revise(kind: string, action: MessageAction, model: string, zone: string): string {
    const row = this.target(action)
    if (this.generating) throw new Error('Generation already running')
    const editing = kind === 'edit'
    const text = str(action.text).trim()
    if (editing ? (!row.editable || !text || text === row.text.trim()) : kind !== 'retry') throw new Error('Invalid revision')
    let retry = ''
    if (!editing) {
      if (row.role === 'assistant') retry = action.target
      else {
        for (let i = this.order.indexOf(action.target) + 1; i < this.order.length; i++) {
          const next = this.entries.get(this.order[i])
          if (next?.role === 'assistant' && !next.id.startsWith('optimistic-')) { retry = next.id; break }
          if (next?.role === 'user') throw new Error('Ambiguous next turn')
        }
      }
    }
    return JSON.stringify({ type: 'generate_response', data: { threadId: this.thread, model: model || undefined,
      tools: ['__auto__'], enabledMCPServerIds: [], userMessageMetadata: { sentAtTimeZone: zone }, fromQuickChat: false,
      userMessage: editing ? { role: 'user', parts: [{ type: 'text', text }] } : null,
      replaceMessageId: editing ? action.target : null, retryOfMessageId: retry || null,
      regenerate: !editing && !retry ? true : undefined } })
  }
  markGenerating(): void {
    this.generating = true
    this.generationClock = ++this.clock
  }
  private merge(row: WireRow, fence: number, live: boolean): string {
    if (!row?.id || !Array.isArray(row.message?.parts) || row.metadata?.isCompactionSummary ||
      (row.threadId && row.threadId !== this.thread) || this.dead.has(row.id)) return ''
    const old = this.entries.get(row.id)
    const next = new Entry(row)
    if (next.key !== row.id && this.entries.has(next.key)) {
      // Replace an optimistic row in place even if assistant output arrived first.
      const at = this.order.indexOf(next.key)
      if (at >= 0 && !old) this.order[at] = row.id
      else this.order = this.order.filter((id: string) => id !== next.key)
      this.entries.delete(next.key)
    }
    if (old && !live && old.live > fence) return row.id
    if (old && old.epoch === next.epoch && next.seq >= 0 && next.seq < old.seq) return row.id
    if (old && next.key === row.id) next.key = old.key
    next.live = live ? ++this.clock : (old?.live ?? 0)
    this.entries.set(row.id, next)
    return row.id
  }
  snapshot(page: Page, fence: number, earlier: boolean = false, replacedPath: boolean = false): void {
    if (page.id !== this.thread || !Array.isArray(page.messages)) throw new Error('Wrong thread')
    const ids: string[] = []
    for (const row of page.messages) {
      const id = this.merge(row, fence, false)
      if (id) ids.push(id)
    }
    const selected = new Set(ids)
    const kept: string[] = []
    for (const id of this.order) {
      if (selected.has(id)) continue
      const old = this.entries.get(id)
      if (!old) continue
      if (earlier || old.live > fence || id.startsWith('optimistic-') || (!replacedPath && (page.messagesOffset ?? 0) > 0)) kept.push(id)
      else this.entries.delete(id)
    }
    if (earlier) this.order = Array.from(new Set(ids.concat(kept)))
    else {
      const before = kept.filter((id: string) => (this.entries.get(id)?.live ?? 0) <= fence && !id.startsWith('optimistic-'))
      const prefix = new Set(before)
      this.order = Array.from(new Set(before.concat(ids, kept.filter((id: string) => !prefix.has(id)))))
    }
    if (earlier || !this.offset || !kept.length) this.offset = page.messagesOffset ?? 0
    if (!earlier && this.generationClock <= fence) this.generating = page.isGenerating === true
  }
  optimistic(id: string, text: string, replyTo?: ReplyTo): void {
    this.merge({ id, threadId: this.thread, message: { role: 'user', parts: [{ type: 'text', text }] }, metadata: { replyTo } }, this.clock, true)
    this.order.push(id)
    this.generating = true
    this.generationClock = ++this.clock
  }
  // True asks the controller for a fresh snapshot (gap, terminal or structural event).
  event(e: ThreadEvent): boolean {
    const d = e.data
    if (!d || (d.threadId || d.id) !== this.thread) return false
    switch (e.type) {
      case 'thread_generating':
      case 'generation_completed':
      case 'generation_error':
        this.generating = e.type === 'thread_generating' && d.isGenerating === true
        this.generationClock = ++this.clock
        return !this.generating && d.reason !== 'reset'
      case 'message_added':
      case 'message_updated':
      case 'message_sync':
      case 'message_streaming': {
        const id = this.merge(d, this.clock, true)
        if (id && !this.order.includes(id)) this.order.push(id)
        return false
      }
      case 'message_deleted':
      case 'message_rollback': {
        const removed = e.type === 'message_deleted' ? [d.id] : (d.mode === 'files-and-messages' ? d.deletedMessageIds || [] : [])
        for (const id of removed) {
          this.dead.add(id)
          this.entries.delete(id)
        }
        this.order = this.order.filter((id: string) => !this.dead.has(id))
        return false
      }
      case 'message_delta': {
        const row = this.entries.get(d.messageId || '')
        if (!row || !Array.isArray(d.deltas)) return true
        for (const delta of d.deltas) {
          if (delta.type === 'tool_output_streaming') continue
          if (row.epoch && delta.streamEpoch && delta.streamEpoch !== row.epoch) return true
          if (!Number.isInteger(delta.seq)) return true
          if (delta.seq <= row.seq) continue
          if (row.seq >= 0 && delta.seq !== row.seq + 1) return true
          const index = delta.partIndex ?? -1
          if (delta.type === 'part_add' && delta.part) {
            if (index > row.parts.length) return true
            if (index === -1 || index === row.parts.length) row.parts.push(delta.part)
          } else if (delta.type === 'text_append') {
            if (!row.parts[index]) return true
            if (row.parts[index].type === 'text') row.parts[index].text = str(row.parts[index].text) + str(delta.text)
          } else if (delta.type === 'part_update' && row.parts[index] && typeof delta.updates?.text === 'string') {
            row.parts[index].text = delta.updates.text
          }
          row.seq = delta.seq
          row.epoch = delta.streamEpoch || row.epoch
          row.live = ++this.clock
        }
        return false
      }
      default: return e.type === 'thread_messages_reloaded'
    }
  }
}
