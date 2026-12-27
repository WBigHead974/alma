// A fresh key pair per session. Health must succeed before multiplexing. JSON (no binary
// framing/compression negotiation). See shared/lib/relayE2E/{session,crypto}.ts.
export interface RelayPrimitives {
  publicPoint: Uint8Array
  nonce: Uint8Array
  encode(text: string): Uint8Array
  decode(data: Uint8Array): string
  base64(data: Uint8Array): string
  unbase64(text: string): Uint8Array
  digest(data: Uint8Array): Uint8Array
  agree(point: Uint8Array): Uint8Array
  derive(secret: Uint8Array, salt: Uint8Array, info: Uint8Array, length: number): Uint8Array
  seal(key: Uint8Array, iv: Uint8Array, plain: Uint8Array): Uint8Array
  open(key: Uint8Array, iv: Uint8Array, sealed: Uint8Array): Uint8Array
  dispose(): void
}

interface ReplyHello { t: string; epk: string; n: string; cr: string }
export interface ReplyFrame { t: string; id: string; status?: number; b?: string; s?: string }
interface Health { status: string; name?: string }
export interface RequestFrames { confirmation: string; request: Uint8Array }

const LABEL = 'alma-relay-e2e/v1'
const MAX_BODY = 65536

export function joinBytes(parts: Uint8Array[]): Uint8Array {
  let size = 0
  for (const part of parts) size += part.length
  const out = new Uint8Array(size)
  let offset = 0
  for (const part of parts) {
    out.set(part, offset)
    offset += part.length
  }
  return out
}

function check(ok: boolean): void {
  if (!ok) throw new Error('Invalid relay response')
}

export class RelayHealth {
  private readonly p: RelayPrimitives
  private readonly salt: Uint8Array
  private incoming = new Uint8Array(0)
  private phase: string = 'new'
  private chunks: Uint8Array[] = []
  private size = 0
  private next = 0
  private sent = 0
  private outgoing = new Uint8Array(0)

  constructor(provider: RelayPrimitives, code: string) {
    this.p = provider
    this.salt = provider.encode(code)
  }

  route(server: string): string {
    check(this.phase === 'new' && server.startsWith('https://'))
    const p = this.p
    const route = p.derive(this.salt, p.encode(LABEL + '/routing'), new Uint8Array(0), 16)
    return 'wss://' + server.slice(8) + '/c/' + p.base64(route) + '/__alma_e2e__'
  }

  hello(): string {
    check(this.phase === 'new')
    this.phase = 'hello'
    return JSON.stringify({ t: 'hi', epk: this.p.base64(this.p.publicPoint), n: this.p.base64(this.p.nonce) })
  }

  authenticate(text: string): RequestFrames {
    check(this.phase === 'hello' && text.length <= 4096)
    this.phase = 'verifying'
    const hi = JSON.parse(text) as ReplyHello
    check(hi.t === 'hi' && typeof hi.epk === 'string' && typeof hi.n === 'string' && typeof hi.cr === 'string')
    const p = this.p
    const point = p.unbase64(hi.epk)
    const nonce = p.unbase64(hi.n)
    const proof = p.unbase64(hi.cr)
    check(point.length === 65 && point[0] === 4 && nonce.length === 16 && proof.length === 32)
    const hash = p.digest(joinBytes([p.encode(LABEL), p.publicPoint, point, p.nonce, nonce]))
    const secret = p.agree(point)
    const derive = (label: string): Uint8Array => p.derive(secret, this.salt, joinBytes([p.encode(label), hash]), 32)
    try {
      const expected = derive('confirm-r|')
      let diff = 0
      for (let i = 0; i < 32; i++) diff |= expected[i] ^ proof[i]
      expected.fill(0)
      check(diff === 0)
      const confirmation = JSON.stringify({ t: 'ok', ci: p.base64(derive('confirm-i|')) })
      this.incoming = derive('s2c|')
      this.outgoing = derive('c2s|')
      const request = this.sealFrame('{"t":"hreq","id":"1","method":"GET","path":"/api/health","headers":{}}')
      this.phase = 'head'
      return { confirmation, request }
    } finally {
      secret.fill(0)
      this.salt.fill(0)
    }
  }

  private sealFrame(text: string): Uint8Array {
    check(this.sent < 0xffffffff)
    const iv = new Uint8Array(12)
    new DataView(iv.buffer).setUint32(8, this.sent++)
    return joinBytes([iv, this.p.seal(this.outgoing, iv, this.p.encode(text))])
  }

  send(text: string): Uint8Array {
    check(this.phase === 'done')
    return this.sealFrame(text)
  }

  private unpack(packet: Uint8Array): ReplyFrame | undefined {
    check(packet.length >= 28 && packet.length <= 16 * 1024 * 1024 && this.next < 0xffffffff)
    const view = new DataView(packet.buffer, packet.byteOffset, 12)
    check(view.getUint32(0) === 0 && view.getUint32(4) === 0)
    const counter = view.getUint32(8)
    if (counter < this.next) return undefined
    // Serial WebSocket; abort instead of accepting a gap in a chunked response.
    check(counter === this.next)
    const bytes = this.p.open(this.incoming, packet.slice(0, 12), packet.slice(12))
    this.next++
    return JSON.parse(this.p.decode(bytes)) as ReplyFrame
  }

  read(packet: Uint8Array): ReplyFrame | undefined {
    check(this.phase === 'done')
    return this.unpack(packet)
  }

  receive(packet: Uint8Array): string | undefined {
    check(this.phase === 'head' || this.phase === 'body')
    check(packet.length <= 100000 && this.next < 256)
    const frame = this.unpack(packet)
    if (!frame || frame.id !== '1') return undefined
    if (frame.t === 'hres') {
      check(this.phase === 'head' && typeof frame.status === 'number' && frame.status >= 200 && frame.status < 300)
      this.phase = 'body'
      return undefined
    }
    check(this.phase === 'body')
    if (frame.t === 'hchunk' && typeof frame.b === 'string') {
      const chunk = this.p.unbase64(frame.b)
      this.size += chunk.length
      check(this.size <= MAX_BODY)
      this.chunks.push(chunk)
      return undefined
    }
    check(frame.t === 'hend')
    this.phase = 'done'
    const data = JSON.parse(this.p.decode(joinBytes(this.chunks))) as Health
    check(data.status === 'ok')
    const name = typeof data.name === 'string' ? data.name.replace(/[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]/g, '').trim() : ''
    return name.slice(0, 64) || 'Alma'
  }

  close(): void {
    if (this.phase === 'closed') return
    this.phase = 'closed'
    this.salt.fill(0)
    this.incoming.fill(0)
    this.outgoing.fill(0)
    for (const chunk of this.chunks) chunk.fill(0)
    this.chunks = []
    this.p.dispose()
  }
}
