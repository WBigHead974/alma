import { pasteboard } from '@kit.BasicServicesKit'
import { RichReply } from './RichReply'
import { RemoteState, RemoteThread, RemoteProject, RemoteModel, RemoteMessage } from '../model/RemoteState'

@Component
export struct RemotePage {
  @Prop @Watch('stateChanged') state: RemoteState
  @Link dark: boolean
  action: (kind: string, value: string) => void = () => {}

  @State private grouped: boolean = true
  @State private query: string = ''
  @State private folded: string[] = []
  @State private draft: string = ''
  @State private selectedMessage: RemoteMessage = { id: '', role: '', text: '' }
  @State private replyId: string = ''
  @State private quotedText: string = ''
  @State private revised: string = ''
  private drafts: Map<string, string> = new Map<string, string>()

  private showActions(message: RemoteMessage): void {
    this.selectedMessage = message
    this.revised = message.text
    this.showSheet('message')
  }

  private canAct(): boolean {
    const id = this.selectedMessage.serverId
    return !!id && this.ready() && this.state.messages.some((m: RemoteMessage) => m.serverId === id)
  }

  private submitAction(kind: string): void {
    if (!this.canAct() || this.state.generating) return
    this.choose(kind, JSON.stringify({ thread: this.state.activeId, target: this.selectedMessage.serverId,
      text: kind === 'edit' ? this.revised.trim() : undefined }))
  }

  private async copySelected(): Promise<void> {
    const text = this.selectedMessage.text
    this.visibleSheet = false
    try {
      const content = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text)
      await pasteboard.getSystemPasteboard().setData(content)
      this.getUIContext().getPromptAction().showToast({ message: '已复制' })
    } catch {
      try { this.getUIContext().getPromptAction().showToast({ message: '复制失败' }) } catch {}
    }
  }
  @State private sheet: string = ''
  @State private visibleSheet: boolean = false
  @State private follow: boolean = true
  private threadId: string = ''
  private feed: Scroller = new Scroller()
  private contentHeight: number = 0
  private anchorHeight: number = 0
  private anchorY: number = 0

  aboutToAppear(): void {
    this.threadId = this.state.activeId
  }

  private stateChanged(): void {
    if (this.threadId !== this.state.activeId) {
      if (this.threadId && this.draft) this.drafts.set(this.threadId, this.draft)
      else this.drafts.delete(this.threadId)
      this.threadId = this.state.activeId
      this.draft = this.drafts.get(this.threadId) || ''
      this.replyId = ''
      this.quotedText = ''
      this.selectedMessage = { id: '', role: '', text: '' }
      this.revised = ''
      this.visibleSheet = false
      this.follow = true
      this.contentHeight = 0
      this.anchorHeight = 0
    }
  }

  private paper(): string { return this.dark ? '#1A1A1E' : '#FFFFFF' }
  private card(): string { return this.dark ? '#232327' : '#F4F4F6' }
  private pill(): string { return this.dark ? '#2D2D33' : '#F1F1F4' }
  private line(): string { return this.dark ? '#333339' : '#E3E3E8' }
  private ink(): string { return this.dark ? '#EDEDF1' : '#1C1C21' }
  private muted(): string { return this.dark ? '#A1A1AA' : '#63636B' }
  private accent(): string { return this.dark ? '#C6C8CE' : '#45474E' }
  private danger(): string { return this.dark ? '#F28B82' : '#D64545' }

  private ready(): boolean {
    return this.state.online && !this.state.busy
  }

  private showSheet(kind: string): void {
    this.sheet = kind
    this.visibleSheet = true
  }

  private choose(kind: string, value: string): void {
    this.visibleSheet = false
    this.action(kind, value)
  }

  private modelName(): string {
    const model = this.state.models.find((item: RemoteModel) => item.id === this.state.model)
    return model ? model.name : (this.state.model || '模型')
  }

  private projects(): RemoteProject[] {
    const result = this.state.projects.slice()
    const ids = new Set<string>()
    result.forEach((p: RemoteProject) => { ids.add(p.id) })
    for (const t of this.state.threads) {
      if (!ids.has(t.projectId)) {
        result.push({ id: t.projectId, name: t.projectId ? '其他项目' : '未分组' })
        ids.add(t.projectId)
      }
    }
    return result
  }

  private matches(project: string, title: string): RemoteThread[] {
    const term = this.query.trim().toLowerCase()
    return this.state.threads.filter((t: RemoteThread) => {
      if (this.grouped && project !== t.projectId) return false
      return !term || title.toLowerCase().includes(term) || t.title.toLowerCase().includes(term) ||
        t.preview.toLowerCase().includes(term)
    })
  }

  private expanded(id: string): boolean {
    return this.query.trim().length > 0 || !this.folded.includes(id)
  }

  private toggle(id: string): void {
    this.folded = this.folded.includes(id) ? this.folded.filter((key: string) => key !== id) : [...this.folded, id]
  }

  private submit(): void {
    if (this.state.generating) {
      this.action('stop', '')
      return
    }
    const text = this.draft.trim()
    if (!this.ready() || !text) return
    if (this.replyId && !this.state.messages.some((m: RemoteMessage) => m.serverId === this.replyId)) {
      try { this.getUIContext().getPromptAction().showToast({ message: '引用消息已变化，请取消引用后重试' }) } catch {}
      return
    }
    this.follow = true
    this.feed.scrollEdge(Edge.Bottom)
    if (this.replyId) {
      this.action('reply', JSON.stringify({ thread: this.state.activeId, target: this.replyId, text }))
    } else this.action('send', text)
    this.draft = ''
    this.replyId = ''
    this.quotedText = ''
  }

  private earlier(): void {
    this.follow = false
    this.anchorHeight = this.contentHeight
    this.anchorY = this.feed.currentOffset().yOffset
    this.action('earlier', '')
  }

  private resizeFeed(height: number): void {
    this.contentHeight = height
    if (this.anchorHeight > 0 && height > this.anchorHeight) {
      this.feed.scrollTo({ xOffset: 0, yOffset: this.anchorY + height - this.anchorHeight })
      this.anchorHeight = 0
    } else if (this.follow) {
      this.feed.scrollEdge(Edge.Bottom)
    }
  }

  @Builder
  private notice() {
    if (this.state.error || !this.state.online || this.state.busy) {
      Row({ space: 10 }) {
        if (this.state.busy) {
          LoadingProgress().width(18).height(18).color(this.muted())
        }
        Text(this.state.error || this.state.status || (this.state.busy ? '正在加载…' : '连接已断开'))
          .layoutWeight(1).fontSize(14).fontColor(this.state.error ? this.danger() : this.muted())
          .maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (!this.state.busy) {
          Button(this.state.online ? '重试' : '重新连接').height(36).fontSize(14)
            .backgroundColor(this.pill()).fontColor(this.ink())
            .onClick(() => { this.action(this.state.online ? 'refresh' : 'reconnect', '') })
        }
      }.width('100%').padding(12).backgroundColor(this.card()).borderRadius(16).margin({ bottom: 8 })
    }
  }

  @Builder
  private threadRows(items: RemoteThread[]) {
    ForEach(items, (item: RemoteThread) => {
      Row({ space: 12 }) {
        Column({ space: 4 }) {
          Text(item.title || '新会话').fontColor(this.ink()).fontSize(16).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (item.preview) {
            Text(item.preview).fontColor(this.muted()).fontSize(13).maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        if (item.generating) {
          LoadingProgress().width(16).height(16).color(this.muted()).accessibilityText('正在生成')
        }
      }.width('100%').constraintSize({ minHeight: 46 }).padding({ left: 16, right: 16, top: 9, bottom: 9 })
        .enabled(this.ready()).onClick(() => { this.action('open', item.id) })
    }, (item: RemoteThread) => JSON.stringify(item))
  }

  @Builder
  private projectGroup(project: RemoteProject, items: RemoteThread[]) {
    if (items.length > 0 || !this.query.trim() || project.name.toLowerCase().includes(this.query.trim().toLowerCase())) {
      Column() {
        Row() {
          Row({ space: 8 }) {
            Text(project.name).fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.ink())
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
            Text(items.length.toString()).fontSize(13).fontColor(this.muted())
            if (!this.query.trim() && items.length > 0) {
              Text(this.expanded(project.id) ? '⌄' : '›').fontColor(this.muted()).fontSize(19)
            }
          }.layoutWeight(1).height(48).enabled(!this.query.trim() && items.length > 0)
            .onClick(() => { this.toggle(project.id) })
          Button('＋').width(44).height(44).padding(0).backgroundColor(Color.Transparent)
            .fontSize(21).fontColor(this.ink()).enabled(this.ready()).accessibilityText('在' + project.name + '新建会话')
            .onClick(() => { this.action('create', project.id) })
        }.width('100%').padding({ left: 16, right: 4 })
        if (this.expanded(project.id)) {
          this.threadRows(items)
        }
      }.width('100%').padding({ bottom: 4 }).borderRadius(18).backgroundColor(this.card()).margin({ bottom: 12 })
    }
  }

  @Builder
  private segment(label: string, grouped: boolean) {
    Button(label, { type: ButtonType.Normal }).layoutWeight(1).height(32).borderRadius(9)
      .backgroundColor(this.grouped === grouped ? this.paper() : Color.Transparent)
      .fontColor(this.grouped === grouped ? this.ink() : this.muted()).fontSize(14)
      .onClick(() => { this.grouped = grouped })
  }

  @Builder
  private home() {
    Row({ space: 8 }) {
      Column({ space: 3 }) {
        Text('会话').fontSize(30).fontWeight(FontWeight.Bold).fontColor(this.ink())
        Text(this.state.name || this.state.status).fontSize(13).fontColor(this.muted())
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      Button('刷新').height(40).fontSize(14).backgroundColor(this.pill()).fontColor(this.ink())
        .enabled(this.ready()).onClick(() => { this.action('refresh', '') })
      Button('设置').height(40).fontSize(14).backgroundColor(this.pill()).fontColor(this.ink())
        .onClick(() => { this.showSheet('settings') })
    }.width('100%').margin({ bottom: 16 })
    TextInput({ text: this.query, placeholder: '搜索会话' }).height(40).borderRadius(14)
      .fontColor(this.ink()).placeholderColor(this.muted()).backgroundColor(this.pill())
      .cancelButton({ style: CancelButtonStyle.INPUT }).onChange((value: string) => { this.query = value })
    Row() {
      this.segment('项目', true)
      this.segment('最近', false)
    }.width('100%').padding(3).borderRadius(12).backgroundColor(this.pill()).margin({ top: 12, bottom: 14 })
    this.notice()
    Scroll() {
      Column() {
        if (this.grouped) {
          ForEach(this.projects(), (project: RemoteProject) => {
            this.projectGroup(project, this.matches(project.id, project.name))
          }, (project: RemoteProject) => JSON.stringify(project))
        } else {
          this.threadRows(this.matches('', ''))
        }
        if (!this.state.busy && this.state.online && !this.state.threads.length && (!this.grouped || !this.state.projects.length)) {
          Text('暂无会话').fontColor(this.muted()).margin({ top: 52 })
        }
      }.width('100%')
    }.layoutWeight(1).width('100%').align(Alignment.Top)
    Button('＋  新建会话').height(48).width('100%').backgroundColor(this.accent()).fontColor(this.paper())
      .enabled(this.ready()).margin({ top: 8 }).onClick(() => {
        if (this.state.projects.length > 0) this.showSheet('create')
        else this.action('create', '')
      })
  }

  @Builder
  private message(message: RemoteMessage) {
    Row() {
      if (message.role === 'user') {
        Column({ space: 7 }) {
          if (message.quote) {
            Text('↩  ' + message.quote).fontSize(13).fontColor(this.muted()).maxLines(3)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Divider().color(this.line())
          }
          Text(message.text).fontSize(17).lineHeight(23).fontColor(this.ink())
        }.constraintSize({ maxWidth: '82%' }).alignItems(HorizontalAlign.Start)
          .backgroundColor(this.pill()).padding({ left: 15, right: 15, top: 10, bottom: 10 }).borderRadius(20)
      } else {
        RichReply({ text: message.text, dark: this.dark })
      }
    }.width('100%').justifyContent(message.role === 'user' ? FlexAlign.End : FlexAlign.Start)
      .parallelGesture(LongPressGesture({ repeat: false, duration: 500 }).onAction(() => { this.showActions(message) }))
  }

  @Builder
  private messageActions() {
    Text(this.selectedMessage.text).fontSize(14).fontColor(this.muted()).width('100%')
      .maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
    Button('复制全文').width('100%').height(46).backgroundColor(this.card()).fontColor(this.ink())
      .onClick(() => { this.copySelected() })
    if (this.canAct() && (this.selectedMessage.role === 'user' || this.selectedMessage.role === 'assistant')) {
      Button('引用回复').width('100%').height(46).backgroundColor(this.card()).fontColor(this.ink())
        .onClick(() => {
          this.replyId = this.selectedMessage.serverId || ''
          this.quotedText = this.selectedMessage.text
          this.visibleSheet = false
        })
      if (!this.state.generating) {
        if (this.selectedMessage.editable) {
          Button('编辑并重新发送').width('100%').height(46).backgroundColor(this.card()).fontColor(this.ink())
            .onClick(() => { this.sheet = 'edit' })
        }
        Button('重新生成').width('100%').height(46).backgroundColor(this.card()).fontColor(this.ink())
          .onClick(() => { this.sheet = 'retry' })
        Button('从此处分支').width('100%').height(46).backgroundColor(this.card()).fontColor(this.ink())
          .onClick(() => { this.submitAction('branch') })
      }
    }
  }

  private panelTitle(): string {
    switch (this.sheet) {
      case 'settings': return '设置'
      case 'model': return '选择模型'
      case 'create': return '选择项目'
      case 'message': return '消息操作'
      case 'edit': return '编辑消息'
      case 'retry': return '重新生成回复？'
      default: return '忘记设备？'
    }
  }

  @Builder
  private chat() {
    Row({ space: 10 }) {
      Column({ space: 1 }) {
        Text(this.state.title || '新会话').fontColor(this.ink()).fontWeight(FontWeight.Medium).fontSize(15)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text('✦  ' + this.modelName()).fontSize(11).fontColor(this.muted()).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }.height(46).constraintSize({ maxWidth: '76%' }).justifyContent(FlexAlign.Center)
        .padding({ left: 16, right: 16 }).borderRadius(24).border({ width: 0.6, color: this.line() })
        .backgroundColor(this.dark ? this.pill() : this.paper()).onClick(() => { this.showSheet('model') })
      Blank()
      Button('返回').height(44).fontColor(this.ink()).backgroundColor(this.pill())
        .onClick(() => { this.action('back', '') })
    }.width('100%').margin({ bottom: 10 })
    this.notice()
    Scroll(this.feed) {
      Column({ space: 20 }) {
        if (this.state.messages.length > 0) {
          if (this.state.hasEarlier) {
            Button('加载更早的消息').fontSize(13).fontColor(this.muted()).backgroundColor(Color.Transparent)
              .enabled(this.ready()).onClick(() => { this.earlier() })
          }
          Repeat<RemoteMessage>(this.state.messages)
            .each((row: RepeatItem<RemoteMessage>) => {
              this.message(row.item)
            }).key((row: RemoteMessage) => row.id)
        } else if (this.ready() && !this.state.generating) {
          Text('发送消息，开始会话').fontColor(this.muted()).margin({ top: 52 })
        }
        if (this.state.generating) {
          Row({ space: 8 }) {
            LoadingProgress().width(18).height(18).color(this.muted())
            Text('正在生成…').fontSize(14).fontColor(this.muted())
          }.width('100%')
        }
      }.width('100%').padding({ top: 8, bottom: 18 })
        .onAreaChange((oldArea: Area, area: Area) => { this.resizeFeed(Number(area.height)) })
    }.layoutWeight(1).width('100%').align(Alignment.Top)
      .onDidScroll(() => { this.follow = this.feed.isAtEnd() })
      .onAreaChange(() => { if (this.follow) this.feed.scrollEdge(Edge.Bottom) })
    if (this.replyId) {
      Row({ space: 8 }) {
        Text('↩  ' + this.quotedText).layoutWeight(1).fontSize(14).fontColor(this.muted()).maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Button('×').height(34).width(34).padding(0).fontColor(this.ink()).backgroundColor(this.pill())
          .accessibilityText('取消引用').onClick(() => { this.replyId = ''; this.quotedText = '' })
      }.width('100%').padding(8).backgroundColor(this.card()).borderRadius(12).margin({ bottom: 6 })
    }
    Row({ space: 6 }) {
      TextArea({ text: this.draft, placeholder: this.replyId ? '回复消息' : '输入消息' }).layoutWeight(1).maxLines(6)
        .constraintSize({ minHeight: 40, maxHeight: 144 }).fontSize(17).fontColor(this.ink())
        .placeholderColor(this.muted()).backgroundColor(Color.Transparent).enterKeyType(EnterKeyType.NEW_LINE)
        .onChange((value: string) => { this.draft = value })
      Button(this.state.generating ? '■' : '↑', { type: ButtonType.Circle }).width(38).height(38).padding(0)
        .fontSize(21).fontColor(this.paper()).backgroundColor(this.accent())
        .accessibilityText(this.state.generating ? '停止生成' : '发送消息')
        .enabled(this.state.online && (this.state.generating || (this.ready() && !!this.draft.trim())))
        .onClick(() => { this.submit() })
    }.width('100%').padding({ left: 4, right: 6, top: 5, bottom: 5 }).alignItems(VerticalAlign.Bottom)
      .borderRadius(26).border({ width: 0.7, color: this.line() }).backgroundColor(this.dark ? this.card() : this.paper())
  }

  @Builder
  private choice(label: string, kind: string, value: string) {
    Row({ space: 8 }) {
      Text(label).fontSize(16).fontColor(this.ink()).layoutWeight(1).maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      if (kind === 'model' && value === this.state.model) {
        Text('✓').fontSize(18).fontColor(this.accent())
      }
    }.width('100%').constraintSize({ minHeight: 50 }).padding(14).borderRadius(14).backgroundColor(this.card())
      .enabled(this.ready() && (kind !== 'model' || !this.state.generating))
      .onClick(() => { this.choose(kind, value) })
  }

  @Builder
  private settings() {
    Text(this.state.name || '电脑').fontSize(19).fontWeight(FontWeight.Medium).fontColor(this.ink())
    Text(this.state.status || (this.state.online ? '已连接' : '已断开')).fontSize(14).fontColor(this.muted())
    Row() {
      Text('深色模式').fontSize(16).fontColor(this.ink())
      Blank()
      Toggle({ type: ToggleType.Switch, isOn: this.dark }).selectedColor(this.accent())
        .onChange((value: boolean) => { this.dark = value })
    }.width('100%').height(54).padding({ left: 14, right: 14 }).borderRadius(14).backgroundColor(this.card())
    Button(this.state.online ? '断开连接' : '重新连接').width('100%').height(48)
      .fontColor(this.ink()).backgroundColor(this.card()).enabled(!this.state.busy)
      .onClick(() => { this.choose(this.state.online ? 'disconnect' : 'reconnect', '') })
    Button('忘记设备').width('100%').height(48).fontColor(this.danger()).backgroundColor(this.card())
      .onClick(() => { this.sheet = 'forget' })
  }

  @Builder
  private panel() {
    Column() {
      Row() {
        Text(this.panelTitle()).fontWeight(FontWeight.Bold).fontSize(20).fontColor(this.ink())
        Blank()
        Button('取消').fontSize(15).fontColor(this.ink()).backgroundColor(this.pill())
          .onClick(() => { this.visibleSheet = false })
      }.width('100%').height(60)
      Scroll() {
        Column({ space: 10 }) {
          if (this.sheet === 'message') {
            this.messageActions()
          } else if (this.sheet === 'edit' || this.sheet === 'retry') {
            if (this.sheet === 'edit') {
              TextArea({ text: this.revised, placeholder: '编辑消息' }).width('100%').height(122)
                .fontColor(this.ink()).backgroundColor(this.card()).onChange((s: string) => { this.revised = s })
            } else {
              Text(this.selectedMessage.text).fontSize(16).fontColor(this.ink()).maxLines(4)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            Text('将从这里重新生成，当前会话后续内容可能改变，并可能产生模型费用。需要保留当前路径时请先创建分支。')
              .fontSize(14).fontColor(this.muted()).lineHeight(21).width('100%')
            Button(this.sheet === 'edit' ? '确认修改并发送' : '确认重新生成').height(48).width('100%')
              .enabled(this.canAct() && !this.state.generating && (this.sheet !== 'edit' ||
                (this.revised.trim().length > 0 && this.revised.trim() !== this.selectedMessage.text.trim())))
              .backgroundColor(this.accent()).fontColor(this.paper()).onClick(() => { this.submitAction(this.sheet) })
          } else if (this.sheet === 'settings') {
            this.settings()
          } else if (this.sheet === 'forget') {
            Text('忘记「' + (this.state.name || '电脑') + '」后，需重新配对才能连接。')
              .fontSize(16).fontColor(this.muted()).margin({ top: 16, bottom: 16 })
            Button('确认忘记设备').height(48).width('100%').backgroundColor(this.danger()).fontColor('#FFFFFF')
              .onClick(() => { this.choose('forget', '') })
          } else if (this.sheet === 'model') {
            this.notice()
            if (this.state.generating) {
              Text('生成结束后可切换模型').fontColor(this.muted()).fontSize(14)
            }
            if (!this.state.models.length && this.ready()) {
              Text('暂无可用模型').fontColor(this.muted())
            }
            ForEach(this.state.models, (model: RemoteModel) => {
              this.choice(model.name || model.id, 'model', model.id)
            }, (model: RemoteModel) => JSON.stringify(model))
          } else {
            this.choice('不指定项目', 'create', '')
            ForEach(this.state.projects, (project: RemoteProject) => {
              this.choice(project.name, 'create', project.id)
            }, (project: RemoteProject) => JSON.stringify(project))
          }
        }.width('100%').padding({ bottom: 24, top: 8 })
      }.layoutWeight(1).width('100%').align(Alignment.Top)
    }.width('100%').height('100%').padding({ left: 18, right: 18 }).backgroundColor(this.paper())
  }

  build() {
    Column() {
      if (this.state.activeId) {
        this.chat()
      } else {
        this.home()
      }
    }.width('100%').height('100%').backgroundColor(this.paper())
      .bindSheet($$this.visibleSheet, this.panel(), {
        height: SheetSize.MEDIUM, dragBar: true, showClose: false, backgroundColor: this.paper()
      })
  }
}
