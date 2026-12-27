import { pasteboard } from '@kit.BasicServicesKit'
import { blocks, inlineParts, MessageBlock, InlinePart } from '../model/MessageBlocks'

// Render untrusted replies as native components only. No HTML or automatic links.
@Component
export struct RichReply {
  @Prop @Watch('parse') text: string = ''
  @Prop dark: boolean = false
  @State private sections: MessageBlock[] = []

  aboutToAppear(): void { this.parse() }

  private parse(): void { this.sections = blocks(this.text) }
  private ink(): string { return this.dark ? '#EDEDF1' : '#1C1C21' }
  private muted(): string { return this.dark ? '#B0B0BA' : '#62626C' }
  private card(): string { return this.dark ? '#242429' : '#F5F5F7' }
  private line(): string { return this.dark ? '#42424B' : '#DCDCE2' }

  private async copy(code: string): Promise<void> {
    try {
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, code))
      this.getUIContext().getPromptAction().showToast({ message: '已复制代码' })
    } catch {
      try { this.getUIContext().getPromptAction().showToast({ message: '代码复制失败' }) } catch {}
    }
  }

  @Builder
  private inline(value: string, size: number, strong: boolean) {
    Text() {
      ForEach(inlineParts(value), (piece: InlinePart) => {
        if (piece.kind === 'code') {
          Span(piece.text).fontFamily('monospace').fontSize(size - 1)
            .textBackgroundStyle({ color: this.dark ? '#37373D' : '#EDEDF1', radius: 4 })
        } else if (piece.kind === 'link') {
          Span(piece.text).fontColor(this.dark ? '#98C7FF' : '#205AA7')
            .decoration({ type: TextDecorationType.Underline })
        } else if (piece.kind === 'bold') {
          Span(piece.text).fontWeight(FontWeight.Bold)
        } else if (piece.kind === 'italic') {
          Span(piece.text).fontStyle(FontStyle.Italic)
        } else {
          Span(piece.text)
        }
      })
    }.fontSize(size).lineHeight(size + 8).fontWeight(strong ? FontWeight.Bold : FontWeight.Normal)
      .fontColor(this.ink()).wordBreak(WordBreak.BREAK_WORD).copyOption(CopyOptions.LocalDevice)
  }

  @Builder
  private panel(section: MessageBlock) {
    if (section.kind === 'code') {
      Column() {
        Row() {
          Text(section.lang || '代码').layoutWeight(1).fontSize(13).fontColor(this.muted()).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Button('复制').fontSize(13).height(36).fontColor(this.muted()).backgroundColor(Color.Transparent)
            .accessibilityText('复制代码').enabled(section.text.length > 0)
            .onClick(() => { this.copy(section.text) })
        }.width('100%').padding({ left: 12, right: 3 })
        Divider().color(this.line())
        Scroll() {
          Text(section.text).fontFamily('monospace').fontSize(15).lineHeight(22).padding(12)
            .fontColor(this.ink()).copyOption(CopyOptions.LocalDevice)
        }.scrollable(ScrollDirection.Horizontal).width('100%').align(Alignment.Start)
      }.width('100%').backgroundColor(this.card()).borderRadius(14).clip(true)
        .border({ width: 0.5, color: this.line() })
    } else if (section.kind === 'table') {
      Scroll() {
        Column() {
          ForEach(section.table, (cells: string[], index: number) => {
            Row() {
              ForEach(cells, (cell: string) => {
                Column() {
                  this.inline(cell, 14, index === 0)
                }.width(122).padding(9).alignItems(HorizontalAlign.Start)
              })
            }.backgroundColor(index === 0 ? this.card() : Color.Transparent)
              .border({ width: { bottom: 0.5 }, color: this.line() })
          })
        }.alignItems(HorizontalAlign.Start)
      }.scrollable(ScrollDirection.Horizontal).align(Alignment.Start).width('100%')
        .border({ color: this.line(), width: 0.6 }).borderRadius(12).clip(true)
    } else if (section.kind === 'quote') {
      Column() {
        this.inline(section.text, 16, false)
      }.width('100%').alignItems(HorizontalAlign.Start).padding(11).backgroundColor(this.card())
        .border({ width: { left: 3 }, color: this.muted() })
    } else if (section.kind === 'list') {
      Row({ space: 8 }) {
        Text(section.marker.length === 1 ? '•' : section.marker).fontSize(17).lineHeight(25).fontColor(this.muted())
        Column() { this.inline(section.text, 17, false) }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      }.width('100%').padding({ left: 4 + Math.min(section.level, 5) * 14 }).alignItems(VerticalAlign.Top)
    } else if (section.kind === 'title') {
      this.inline(section.text, Math.max(17, 25 - 2 * section.level), true)
    } else {
      this.inline(section.text, 17, false)
    }
  }

  build() {
    Column({ space: 10 }) {
      ForEach(this.sections, (section: MessageBlock) => { this.panel(section) })
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
