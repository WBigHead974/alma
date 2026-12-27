import { webSocket } from '@kit.NetworkKit'
import { PairingLink } from '../model/PairingLink'
import { RelayHealth, ReplyFrame, joinBytes } from '../model/RelayHealth'
import { HarmonyCrypto } from './HarmonyCrypto'

class Pending {
  status: number = 0
  timer: number = -1
  chunks: Uint8Array[] = []
  size: number = 0
  resolve: (value: string) => void
  reject: (err: Error) => void
  constructor(resolve: (value: string) => void, reject: (err: Error) => void) {
    this.resolve = resolve
    this.reject = reject
  }
}

// Each dial owns its own socket, request table, counters and keys. Never replay writes.
export class RemoteTunnel {
  private socket = webSocket.createWebSocket()
  private crypto = new HarmonyCrypto()
  private relay: RelayHealth
  private calls = new Map<string, Pending>()
  private serial: Promise<void> = Promise.resolve()
  private sequence = 2
  private handshake = true
  private closed = false
  private ready = false
  private timer = -1
  private heartbeat = -1
  private resolveOpen?: (name: string) => void
  private rejectOpen?: (e: Error) => void
  private address: string
  private name: string = ''
  onEvent: (data: string) => void = () => {}
  onDrop: () => void = () => {}

  constructor(link: PairingLink) {
    this.relay = new RelayHealth(this.crypto, link.code)
    this.address = link.serverUrl
  }

  isOpen(): boolean { return this.ready && !this.closed }

  open(): Promise<string> {
    return new Promise<string>((resolve, reject) => {
      this.resolveOpen = resolve
      this.rejectOpen = reject
      this.timer = setTimeout(() => this.close(), 25000)
      try {
        this.socket.on('error', () => this.close())
        this.socket.on('close', () => this.close())
        this.socket.on('open', (err) => {
          if (this.closed) {
            this.socket.close().catch(() => {})
            return
          }
          try {
            if (err && err.code) return this.close()
            this.write(this.relay.hello())
          } catch { this.close() }
        })
        this.socket.on('message', (err, data) => {
          if (this.closed) return
          try {
            if (err && err.code) return this.close()
            if (this.handshake && typeof data === 'string') {
              const pair = this.relay.authenticate(data)
              this.handshake = false
              this.write(pair.confirmation)
              this.write(pair.request.buffer as ArrayBuffer)
            } else if (data instanceof ArrayBuffer && !this.handshake) {
              this.packet(new Uint8Array(data))
            } else this.close()
          } catch { this.close() }
        })
        this.socket.connect(this.relay.route(this.address)).then((ok: boolean) => {
          if (!ok) this.close()
        }).catch(() => this.close())
      } catch { this.close() }
    })
  }

  private write(data: string | ArrayBuffer): void {
    this.serial = this.serial.then(async () => {
      if (!this.closed && !await this.socket.send(data)) this.close()
    }).catch(() => this.close())
  }

  private send(text: string): void {
    if (this.closed) throw new Error('Closed')
    try {
      this.write(this.relay.send(text).buffer as ArrayBuffer)
    } catch {
      this.close()
      throw new Error('Send failed')
    }
  }

  private packet(data: Uint8Array): void {
    if (!this.name) {
      const verified = this.relay.receive(data)
      if (verified) {
        this.name = verified
        this.send('{"t":"wopen","id":"threads","path":"/ws/threads"}')
      }
      return
    }
    const frame = this.relay.read(data)
    if (!frame) return
    if (frame.id !== 'threads') {
      this.response(frame)
      return
    }
    if (frame.t === 'wopened' && !this.ready) {
      this.ready = true
      clearTimeout(this.timer)
      this.heartbeat = setInterval(() => {
        this.request('/api/health').then((body: string) => {
          const health = JSON.parse(body) as Record<string, string>
          if (health.status !== 'ok') this.close()
        }).catch(() => this.close())
      }, 30000)
      if (this.resolveOpen) this.resolveOpen(this.name)
      this.resolveOpen = undefined
      this.rejectOpen = undefined
    } else if (frame.t === 'wmsg' && this.ready) {
      if (typeof frame.s === 'string') this.onEvent(frame.s)
      else if (frame.b) this.onEvent(this.crypto.decode(this.crypto.unbase64(frame.b)))
    } else if (frame.t === 'werr' || frame.t === 'wclose') this.close()
  }

  private response(frame: ReplyFrame): void {
    const call = this.calls.get(frame.id)
    if (!call) return
    if (frame.t === 'hres' && !call.status && typeof frame.status === 'number') {
      call.status = frame.status
      return
    }
    if (frame.t === 'hchunk' && call.status && typeof frame.b === 'string') {
      const bytes = this.crypto.unbase64(frame.b)
      call.size += bytes.length
      if (call.size <= 16 * 1024 * 1024 && call.chunks.length < 4096) {
        call.chunks.push(bytes)
        return
      }
    }
    clearTimeout(call.timer)
    this.calls.delete(frame.id)
    if (frame.t === 'hend' && call.status >= 200 && call.status < 300) {
      try {
        call.resolve(this.crypto.decode(joinBytes(call.chunks)))
      } catch { call.reject(new Error('Invalid reply')) }
    } else call.reject(new Error('Request failed'))
  }

  request(path: string, body?: string, update: boolean = false): Promise<string> {
    return new Promise<string>((resolve, reject) => {
      if (!this.ready || this.closed || this.calls.size >= 12) {
        reject(new Error('Unavailable'))
        return
      }
      const id = String(this.sequence++)
      const pending = new Pending(resolve, reject)
      pending.timer = setTimeout(() => this.close(), 25000)
      this.calls.set(id, pending)
      try {
        const headers: Record<string, string> = {}
        if (body !== undefined) headers['content-type'] = 'application/json'
        const method = body === undefined ? 'GET' : (update ? 'PUT' : 'POST')
        const b = body === undefined ? undefined : this.crypto.base64(this.crypto.encode(body))
        this.send(JSON.stringify({ t: 'hreq', id, method, path, headers, b }))
      } catch { this.close() }
    })
  }

  command(payload: string): void {
    if (!this.ready) throw new Error('Not connected')
    this.send(JSON.stringify({ t: 'wmsg', id: 'threads', s: payload }))
  }

  close(): void {
    if (this.closed) return
    this.closed = true
    clearTimeout(this.timer)
    clearInterval(this.heartbeat)
    const err = new Error('Connection closed')
    if (this.rejectOpen) this.rejectOpen(err)
    this.calls.forEach((call: Pending) => {
      clearTimeout(call.timer)
      call.reject(err)
    })
    this.calls.clear()
    try { this.relay.close() } catch {}
    try { this.socket.close().catch(() => {}) } catch {}
    if (this.ready) this.onDrop()
    this.ready = false
    this.onDrop = () => {}
    this.onEvent = () => {}
  }
}
