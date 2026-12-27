export interface PairingLink {
  serverUrl: string
  code: string
  host: string
}

function validHost(name: string): boolean {
  if (name.length > 253) return false
  const labels = name.split('.')
  // Reject ambiguous short, octal and hexadecimal IP spellings.
  if (/^(?:[0-9]+|0x[0-9a-f]*)$/i.test(labels[labels.length - 1])) {
    return labels.length === 4 && labels.every((part: string) =>
      /^(?:0|[1-9][0-9]{0,2})$/.test(part) && Number(part) <= 255)
  }
  return labels.every((part: string) => /^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/i.test(part))
}

export function parsePairingLink(raw: string): PairingLink | undefined {
  const prefix = 'alma://connect?'
  if (typeof raw !== 'string' || raw.length > 4096) return undefined
  const text = raw.trim()
  if (!text.startsWith(prefix) || /[^\x21-\x7e]/.test(text)) return undefined
  const fields = text.slice(prefix.length).split('&')
  if (fields.length !== 3 || !fields.includes('e2e=1')) return undefined
  const u = fields.find((item: string) => item.startsWith('u='))
  const k = fields.find((item: string) => item.startsWith('k='))
  if (!u || !k) return undefined

  let target: string
  let code: string
  try {
    target = decodeURIComponent(u.slice(2))
    code = decodeURIComponent(k.slice(2))
  } catch {
    return undefined
  }
  // generateConnectCode() creates 32 bytes, encoded as unpadded base64url.
  if (!/^[a-zA-Z0-9_-]{43}$/.test(code) || /[^\x21-\x7e]/.test(target)) return undefined

  // Validate before any URL normalisation. Only unreserved proxy path segments
  // survive, so a second decoder cannot introduce delimiters or traversal.
  const match = /^https:\/\/([a-z0-9.-]+)(?::([1-9][0-9]{0,4}))?((?:\/[a-z0-9._~-]+)*)\/?$/i.exec(target)
  if (!match || !validHost(match[1]) || Number(match[2]) > 65535) return undefined
  const path = match[3]
  if (path.split('/').some((part: string) => part === '.' || part === '..') || /\/c\//i.test(path)) {
    return undefined
  }
  const host = match[1].toLowerCase() + (match[2] ? ':' + match[2] : '')
  return { serverUrl: 'https://' + host + path, code, host }
}
