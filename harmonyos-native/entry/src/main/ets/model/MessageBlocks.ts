// Display data only: neither destinations nor fenced content are executed.
export interface MessageBlock {
  kind: string
  text: string
  lang: string
  table: string[][]
  level: number
  marker: string
}

export interface InlinePart {
  kind: string
  text: string
  href: string
}

export function inlineParts(text: string): InlinePart[] {
  const parts: InlinePart[] = []
  const token = /`([^`\n]+)`|(!?)\[([^\]\n]+)\]\(([^()\s]+)\)|\*\*([^*\n]+)\*\*|__([^_\n]+)__|\*([^*\n]+)\*|_([^_\n]+)_|https?:\/\/[^\s<>]+/g
  let start = 0
  let match = token.exec(text)
  while (match !== null) {
    const raw = match[0]
    const pos = match.index
    const end = pos + raw.length
    let kind = 'text'
    let value = raw
    let href = ''
    if (match[1]) {
      kind = 'code'
      value = match[1]
    } else if (match[3]) {
      if (!match[2] && /^https?:\/\//i.test(match[4])) {
        kind = 'link'
        value = match[3]
        href = match[4]
      }
    } else if (raw.startsWith('http')) {
      kind = 'link'
      href = raw
    } else if (!raw.startsWith('_') || !(/[a-zA-Z0-9]/.test(text.charAt(pos - 1)) || /[a-zA-Z0-9]/.test(text.charAt(end)))) {
      kind = match[5] || match[6] ? 'bold' : 'italic'
      value = match[5] || match[6] || match[7] || match[8]
    }
    if (kind !== 'text' && text.charAt(pos - 1) !== '\\') {
      if (start < pos) parts.push({ kind: 'text', text: text.slice(start, pos), href: '' })
      parts.push({ kind, text: value, href })
      start = end
    }
    match = token.exec(text)
  }
  if (start < text.length) parts.push({ kind: 'text', text: text.slice(start), href: '' })
  return parts
}

function cells(line: string): string[] {
  const row = line.trim().replace(/^\|/, '')
  const result: string[] = []
  let cell = ''
  let code = false
  for (let i = 0; i < row.length; i++) {
    const ch = row.charAt(i)
    if (ch === '\\' && row.charAt(i + 1) === '|') {
      cell += '|'
      i++
    } else if (ch === '|' && !code) {
      result.push(cell.trim())
      cell = ''
    } else {
      if (ch === '`') code = !code
      cell += ch
    }
  }
  if (cell.length || !row.endsWith('|')) result.push(cell.trim())
  return result
}

function block(kind: string, text: string): MessageBlock {
  return { kind, text, lang: '', table: [], level: 0, marker: '' }
}

export function blocks(text: string): MessageBlock[] {
  const out: MessageBlock[] = []
  const lines = text.split(/\r?\n/)
  const paragraph: string[] = []
  const flush = (): void => {
    if (paragraph.length) out.push(block('text', paragraph.join('\n')))
    paragraph.length = 0
  }
  let i = 0
  while (i < lines.length) {
    const line = lines[i++]
    const fence = /^\s*(`{3,}|~{3,})(.*)$/.exec(line)
    const heading = /^\s*(#{1,6})\s+(.+)$/.exec(line)
    const item = /^(\s*)([-+*]|\d+[.)])\s+(.+)$/.exec(line)
    const divider = line.includes('|') && i < lines.length && lines[i].includes('|') ? cells(lines[i]) : []
    if (fence && !(fence[1].startsWith('`') && fence[2].includes('`'))) {
      flush()
      const body: string[] = []
      while (i < lines.length) {
        const next = lines[i++]
        const close = next.trim()
        if (close.startsWith(fence[1]) && /^(`+|~+)$/.test(close)) break
        body.push(next)
      }
      const code = block('code', body.join('\n'))
      code.lang = fence[2].trim()
      out.push(code)
    } else if (divider.length && divider.every((cell: string) => /^:?-{3,}:?$/.test(cell)) && cells(line).length === divider.length) {
      flush()
      i++
      const table = block('table', '')
      table.table.push(cells(line))
      while (i < lines.length && lines[i].includes('|') && !/^\s*(`{3,}|~{3,})/.test(lines[i])) {
        table.table.push(cells(lines[i++]))
      }
      out.push(table)
    } else if (heading) {
      flush()
      const title = block('title', heading[2])
      title.level = heading[1].length
      out.push(title)
    } else if (/^\s*>/.test(line)) {
      flush()
      const quote = [line.replace(/^\s*> ?/, '')]
      while (i < lines.length && /^\s*>/.test(lines[i])) quote.push(lines[i++].replace(/^\s*> ?/, ''))
      out.push(block('quote', quote.join('\n')))
    } else if (item) {
      flush()
      const entry = block('list', item[3])
      entry.marker = item[2]
      entry.level = Math.floor(item[1].length / 2)
      out.push(entry)
    } else if (!line.trim()) {
      flush()
    } else {
      paragraph.push(line)
    }
  }
  flush()
  return out
}
