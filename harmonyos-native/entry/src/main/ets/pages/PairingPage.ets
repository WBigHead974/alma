import { scanBarcode, scanCore } from '@kit.ScanKit'
import { BusinessError } from '@kit.BasicServicesKit'
import { PairingLink, parsePairingLink } from '../model/PairingLink'
import { RemoteTunnel } from '../network/RemoteTunnel'
import { MobileClient } from '../network/MobileClient'

@Component
export struct PairingPage {
  @Prop dark: boolean = false
  @Prop fromSettings: boolean = false
  @Prop @Watch('handlePageHide') hideCount: number = 0
  leave: () => void = () => {}
  @State private step: string = 'start'
  @State private input: string = ''
  @State private host: string = ''
  @State private notice: string = ''
  private pending?: PairingLink
  client: MobileClient = new MobileClient()
  private probe?: RemoteTunnel
  private epoch: number = 0

  private reset(): void {
    this.epoch++
    this.probe?.close()
    this.probe = undefined
    this.input = ''
    this.pending = undefined
    this.notice = ''
    this.host = ''
    this.step = 'start'
  }

  private handlePageHide(): void {
    // System scanning temporarily covers the app; its callback owns that flow.
    if (this.step !== 'scan') this.reset()
  }

  aboutToDisappear(): void {
    this.reset()
  }

  private review(raw: string): void {
    this.reset()
    const parsed = parsePairingLink(raw)
    if (!parsed) {
      this.notice = '无法识别，请使用电脑「远程访问」生成的 HTTPS 端到端加密配对链接。'
      return
    }
    this.pending = parsed
    this.host = parsed.host
    this.step = 'review'
  }

  private async scan(): Promise<void> {
    this.reset()
    const current = this.epoch
    this.step = 'scan'
    try {
      const ctx = this.getUIContext().getHostContext()
      if (!ctx) throw new Error('Context unavailable')
      const result = await scanBarcode.startScanForResult(ctx, {
        scanTypes: [scanCore.ScanType.QR_CODE], enableMultiMode: false, enableAlbum: false
      })
      if (current === this.epoch) this.review(result.originalValue)
    } catch (error) {
      if (current !== this.epoch) return
      this.reset()
      if ((error as BusinessError).code !== 1000500002) this.notice = '无法扫码，可改为手动粘贴链接。'
    }
  }

  private async verify(): Promise<void> {
    if (this.step !== 'review' || !this.pending) return
    const current = this.epoch
    this.step = 'checking'
    try {
      const link = this.pending
      const tunnel = new RemoteTunnel(link)
      this.probe = tunnel
      this.pending = undefined
      const name = await tunnel.open()
      if (current !== this.epoch) { tunnel.close(); return }
      this.probe = undefined
      this.step = 'saving'
      try {
        await this.client.accept(link, tunnel, name)
      } catch {
        tunnel.close()
        if (current !== this.epoch) return
        this.reset()
        this.notice = '配对信息无法安全保存，请解锁手机后重试。'
      }
    } catch {
      if (current !== this.epoch) return
      this.reset()
      this.notice = '未能验证连接。请检查电脑是否在线、远程访问是否开启，并使用最新二维码重试。'
    }
  }

  build() {
    Scroll() {
      Column({ space: 15 }) {
        Image($r('app.media.app_icon')).width(84).height(84).borderRadius(22).margin({ bottom: 5 })
        Text(this.fromSettings ? '连接电脑' : 'Alma').fontSize(34).fontWeight(FontWeight.Bold)
          .fontColor(this.dark ? '#F3F4FF' : '#202238')
        Text('在电脑上打开 Alma → 设置 → 远程访问').fontSize(15).textAlign(TextAlign.Center)
          .fontColor(this.dark ? '#C4C8DF' : '#525979').margin({ bottom: 18 })
        if (this.step === 'start') {
          Button('扫描二维码').height(50).width('100%').borderRadius(15).backgroundColor('#5844BE')
            .onClick(() => { this.scan() })
          Button('粘贴配对链接').height(48).width('100%').borderRadius(15).fontColor('#48359E')
            .backgroundColor('#EBE8FF').onClick(() => { this.reset(); this.step = 'paste' })
        } else if (this.step === 'paste') {
          TextInput({ text: this.input, placeholder: '在此粘贴加密配对链接' }).type(InputType.Password)
            .showPasswordIcon(false).enableAutoFill(false).copyOption(CopyOptions.None)
            .onChange((value: string) => { this.input = value })
          Button('检查链接').height(48).width('100%').enabled(this.input.trim().length > 0)
            .backgroundColor('#5844BE').onClick(() => { this.review(this.input) })
        } else if (this.step === 'review') {
          Text('请核对中继地址，仅连接你信任的主机').fontSize(14).fontColor(this.dark ? '#C4C8DF' : '#525979')
          Text(this.host).fontSize(19).fontWeight(FontWeight.Medium).fontColor(this.dark ? '#F3F4FF' : '#202238')
            .wordBreak(WordBreak.BREAK_ALL).textAlign(TextAlign.Center)
          Button('确认配对并连接').height(48).width('100%').backgroundColor('#5844BE')
            .onClick(() => { this.verify() })
        } else {
          LoadingProgress().width(38).height(38).color('#8373D9')
          Text(this.step === 'scan' ? '等待扫码' : '正在验证加密连接…').fontColor(this.dark ? '#C4C8DF' : '#525979')
        }
        if (this.notice.length > 0) {
          Text(this.notice).fontSize(15).lineHeight(23).padding(14).width('100%').borderRadius(14)
            .backgroundColor(this.dark ? '#25293D' : '#FFFFFF').fontColor(this.dark ? '#ECEDFF' : '#373459')
        }
        Text('配对后仅在本机安全保存连接信息，自动连接电脑并同步会话。可在设置中忘记设备。').fontSize(13).textAlign(TextAlign.Center)
          .fontColor(this.dark ? '#ADB2CC' : '#656B84')
        Button(this.step !== 'start' ? '取消' : (this.fromSettings ? '返回设置' : '进入离线演示'))
          .enabled(this.step !== 'saving').fontSize(15).backgroundColor(Color.Transparent).fontColor(this.dark ? '#C1B6FF' : '#5844BE')
          .onClick(() => {
            if (this.step !== 'start') this.reset()
            else this.leave()
          })
      }.width('100%').constraintSize({ maxWidth: 460 }).padding({ left: 8, right: 8, top: 16, bottom: 16 })
    }.width('100%').height('100%').scrollBar(BarState.Off)
  }
}
