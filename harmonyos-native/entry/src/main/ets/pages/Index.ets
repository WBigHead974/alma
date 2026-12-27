import { LocalChat, LocalMessage, appendLocal, filterLocal } from '../model/LocalChat'

import { ModelProblem, modelProblemText } from '../model/AgentModels'

import { PairingPage } from './PairingPage'
import { RemotePage } from './RemotePage'
import { MobileClient } from '../network/MobileClient'
import { RemoteState } from '../model/RemoteState'

@Entry
@Component
struct Index {
  @State private dark: boolean = false
  @State private page: string = 'loading'
  @State private remote: RemoteState = new RemoteState()
  private client: MobileClient = new MobileClient()

  aboutToAppear(): void {
    this.client.changed = (s: RemoteState) => { this.remote = s; this.page = 'remote' }
    this.client.unpaired = () => { this.remote = new RemoteState(); this.page = 'welcome' }
  }

  onPageShow(): void {
    if (this.page === 'loading' || this.page === 'remote') this.client.show()
  }

  aboutToDisappear(): void { this.client.hide() }
  @State private hideCount: number = 0
  @State private grouped: boolean = true
  @State private query: string = ''
  @State private draft: string = ''
  @State private chats: LocalChat[] = [
    { id: 1, project: '个人空间', title: '周末旅行清单', messages: [] },
    { id: 2, project: '工作', title: '产品设计周报', messages: [] },
    { id: 3, project: '个人空间', title: '阅读笔记', messages: [] }
  ]
  @State private active: LocalChat = { id: 0, project: '', title: '', messages: [] }
  @State private showExamples: boolean = false
  private readonly examples: ModelProblem[] = [
    { code: 'missing', command: 'agy models' },
    { code: 'timeout', command: 'agy models' },
    { code: 'empty', command: 'omp models --json' },
    { code: 'failed', command: 'omp models --json', detail: '示例：插件版本不匹配' }
  ]
  private nextId: number = 4
  private feed: Scroller = new Scroller()

  private ink(): string {
    return this.dark ? '#F3F4FF' : '#202238'
  }

  private muted(): string {
    return this.dark ? '#ADB2CC' : '#656B84'
  }

  private surface(): string {
    return this.dark ? '#222638' : '#FFFFFF'
  }

  private tint(): string {
    return this.dark ? '#373459' : '#EBE8FF'
  }

  private accent(): string {
    return this.dark ? '#C1B6FF' : '#5844BE'
  }

  onPageHide(): void {
    if (this.page === 'remote' || this.page === 'loading') this.client.hide()
    this.hideCount++
  }

  onBackPress(): boolean {
    if (this.page === 'remote') {
      if (!this.remote.activeId) return false
      this.client.action('back', '')
      return true
    }
    if (this.page === 'welcome') {
      this.hideCount++
      return false
    }
    if (this.page === 'home') {
      if (this.query.length === 0) {
        return false
      }
      this.query = ''
    } else {
      this.page = this.page === 'pair' ? 'settings' : 'home'
    }
    return true
  }

  private openChat(chat: LocalChat): void {
    this.active = chat
    this.draft = ''
    this.page = 'chat'
  }

  private createChat(project: string): void {
    const chat: LocalChat = { id: this.nextId++, project: project, title: '新会话', messages: [] }
    this.chats = [chat, ...this.chats]
    this.query = ''
    this.openChat(chat)
  }

  private send(): void {
    const chat = appendLocal(this.active, this.draft)
    if (chat === this.active) {
      return
    }
    this.active = chat
    this.chats = [chat, ...this.chats.filter((item: LocalChat) => item.id !== chat.id)]
    this.draft = ''
  }

  private matches(project: string): LocalChat[] {
    return filterLocal(this.chats, project, this.query)
  }

  @Builder
  private header(title: string) {
    Row({ space: 12 }) {
      Button('‹ 返回').fontSize(15).fontColor(this.accent()).backgroundColor(this.tint())
        .height(40).onClick(() => { this.onBackPress() })
      Text(title).fontSize(21).fontWeight(FontWeight.Bold).fontColor(this.ink())
        .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
    }.width('100%').height(64)
  }

  @Builder
  private section(project: string) {
    if (this.matches(project).length > 0) {
      Column({ space: 8 }) {
        Row() {
          Text(project || '最近会话').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.muted())
          Text(this.matches(project).length.toString()).fontSize(13).fontColor(this.muted()).margin({ left: 8 })
          Blank()
          if (project.length > 0) {
            Button('＋').fontSize(20).width(40).height(36).padding(0).fontColor(this.accent())
              .backgroundColor(Color.Transparent).accessibilityText('在' + project + '新建会话')
              .onClick(() => { this.createChat(project) })
          }
        }.width('100%').height(36)
        ForEach(this.matches(project), (chat: LocalChat) => {
          Row({ space: 12 }) {
            Text(chat.project === '工作' ? '工' : '私').fontSize(15).fontWeight(FontWeight.Bold)
              .fontColor(this.accent()).backgroundColor(this.tint()).width(38).height(38)
              .textAlign(TextAlign.Center).borderRadius(13)
            Column({ space: 5 }) {
              Text(chat.title).fontSize(17).fontColor(this.ink()).fontWeight(FontWeight.Medium)
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(chat.messages.length > 0 ? '我：' + chat.messages[chat.messages.length - 1].text : '暂无消息')
                .fontSize(13).fontColor(this.muted()).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            Text('›').fontSize(23).fontColor(this.muted())
          }.width('100%').padding(15).borderRadius(18).backgroundColor(this.surface())
            .onClick(() => { this.openChat(chat) })
        }, (chat: LocalChat) => chat.id.toString() + ':' + chat.messages.length.toString())
      }.width('100%').margin({ top: 14 })
    }
  }

  @Builder
  private home() {
    Row() {
      Column({ space: 4 }) {
        Text('Alma').fontSize(34).fontWeight(FontWeight.Bold).fontColor(this.ink())
        Text('●  离线演示 · 仅本机').fontSize(13).fontColor(this.muted())
      }.alignItems(HorizontalAlign.Start)
      Blank()
      Button('设置').fontColor(this.accent()).backgroundColor(this.tint()).height(40)
        .onClick(() => { this.page = 'settings' })
    }.width('100%').margin({ bottom: 18 })
    TextInput({ text: this.query, placeholder: '搜索项目、会话或消息' })
      .height(46).borderRadius(16).backgroundColor(this.surface()).fontColor(this.ink())
      .placeholderColor(this.muted()).onChange((value: string) => { this.query = value })
    Row({ space: 8 }) {
      Button('项目').fontSize(15).height(36).backgroundColor(this.grouped ? this.tint() : Color.Transparent)
        .fontColor(this.grouped ? this.accent() : this.muted()).onClick(() => { this.grouped = true })
      Button('最近').fontSize(15).height(36).backgroundColor(this.grouped ? Color.Transparent : this.tint())
        .fontColor(this.grouped ? this.muted() : this.accent()).onClick(() => { this.grouped = false })
    }.width('100%').margin({ top: 14 })
    Scroll() {
      Column() {
        if (this.matches('').length === 0) {
          Text('没有匹配的会话').fontColor(this.muted()).margin({ top: 44, bottom: 16 })
          Button('清空搜索').fontColor(this.accent()).backgroundColor(this.tint())
            .onClick(() => { this.query = '' })
        } else if (this.grouped) {
          this.section('个人空间')
          this.section('工作')
        } else {
          this.section('')
        }
      }.width('100%').padding({ bottom: 16 })
    }.layoutWeight(1).width('100%').align(Alignment.Top).scrollBar(BarState.Off)
    Button('＋  新建会话').width('100%').height(50).fontSize(17).fontColor('#FFFFFF')
      .backgroundColor('#6450CB').margin({ top: 10 }).onClick(() => { this.createChat('个人空间') })
  }

  @Builder
  private chatView() {
    this.header(this.active.title)
    Text('离线演示 · 消息仅在本机显示，模型不会回复。')
      .width('100%').padding(14).fontSize(13).fontColor(this.accent()).backgroundColor(this.tint()).borderRadius(14)
    Scroll(this.feed) {
      Column({ space: 12 }) {
        if (this.active.messages.length === 0) {
          Text(this.active.project + ' · 暂无消息').fontColor(this.muted()).fontSize(14).margin({ top: 32 })
        }
        ForEach(this.active.messages, (message: LocalMessage) => {
          Row() {
            Text(message.text).constraintSize({ maxWidth: '84%' }).padding(14).fontSize(16).lineHeight(24)
              .fontColor('#FFFFFF').backgroundColor('#6450CB').borderRadius(18)
          }.width('100%').justifyContent(FlexAlign.End)
        }, (message: LocalMessage) => message.sendKey)
      }.width('100%').padding({ top: 18, bottom: 18 })
        .onAreaChange(() => { this.feed.scrollEdge(Edge.Bottom) })
    }.layoutWeight(1).width('100%').align(Alignment.Top)
    Row({ space: 10 }) {
      TextInput({ text: this.draft, placeholder: '输入消息' }).layoutWeight(1).height(48)
        .fontColor(this.ink()).placeholderColor(this.muted()).backgroundColor(this.surface())
        .enterKeyType(EnterKeyType.Send).onChange((value: string) => { this.draft = value })
        .onSubmit(() => { this.send() })
      Button('发送').height(46).backgroundColor('#6450CB').fontColor('#FFFFFF')
        .enabled(this.draft.trim().length > 0).onClick(() => { this.send() })
    }.width('100%').padding({ top: 10 })
  }

  @Builder
  private preferences() {
    this.header('设置')
    Scroll() {
      Column({ space: 14 }) {
          Row() {
            Text('深色模式').fontSize(17).fontColor(this.ink())
            Blank()
            Toggle({ type: ToggleType.Switch, isOn: this.dark }).selectedColor('#7865DC')
              .onChange((value: boolean) => { this.dark = value })
          }.width('100%').padding(18).backgroundColor(this.surface()).borderRadius(18)
          Row() {
            Text('配对电脑').fontSize(17).fontColor(this.ink())
            Blank()
            Text('未连接  ›').fontColor(this.muted()).fontSize(15)
          }.width('100%').padding(18).backgroundColor(this.surface()).borderRadius(18)
            .onClick(() => { this.page = 'pair' })
          Column({ space: 12 }) {
            Row() {
              Text('模型列表为空的原因').fontSize(16).fontColor(this.ink()).layoutWeight(1)
              Button(this.showExamples ? '收起' : '看示例').fontSize(14)
                .backgroundColor(this.tint()).fontColor(this.accent())
                .onClick(() => { this.showExamples = !this.showExamples })
            }.width('100%')
            if (this.showExamples) {
              Text('以下仅为示例，不是本机检测结果。').fontSize(14).fontColor(this.accent()).width('100%')
              ForEach(this.examples, (p: ModelProblem) => {
                Text(modelProblemText(0, false, p)).fontSize(14).fontColor(this.muted()).width('100%')
              }, (p: ModelProblem) => p.code)
            }
          }.width('100%').padding(18).backgroundColor(this.surface()).borderRadius(18)
          Text('离线演示不会连接电脑或调用模型。会话和消息只保留在内存中，重启应用后会重置。')
            .fontColor(this.muted()).fontSize(14).lineHeight(23).width('100%')
      }.width('100%').padding({ top: 12 })
    }.layoutWeight(1).width('100%').align(Alignment.Top)
  }

  build() {
    Column() {
      if (this.page === 'loading') {
        LoadingProgress().width(36).height(36)
      } else if (this.page === 'remote') {
        RemotePage({ state: this.remote, dark: $dark, action: (kind: string, value: string) => { this.client.action(kind, value) } })
      } else if (this.page === 'welcome' || this.page === 'pair') {
        PairingPage({ client: this.client,
          dark: this.dark, fromSettings: this.page === 'pair', hideCount: this.hideCount,
          leave: () => { this.page = this.page === 'pair' ? 'settings' : 'home' }
        })
      } else if (this.page === 'home') {
        this.home()
      } else if (this.page === 'chat') {
        this.chatView()
      } else {
        this.preferences()
      }
    }.width('100%').height('100%').padding({ left: 20, right: 20, top: 36, bottom: 28 })
      .backgroundColor(this.dark ? '#141624' : '#F4F5FB')
  }
}
