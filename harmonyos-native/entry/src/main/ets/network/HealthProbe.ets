import { webSocket } from '@kit.NetworkKit'
import { PairingLink } from '../model/PairingLink'
import { RelayHealth } from '../model/RelayHealth'
import { HarmonyCrypto } from './HarmonyCrypto'

// This connection is single-use. No redirects to a direct HTTP API, credential
// persistence, writing to a thread, or reconnecting after cancellation.
export class HealthProbe {
  private stop?: () => void

  cancel(): void {
    if (this.stop) this.stop()
  }

  async check(link: PairingLink): Promise<string> {
    this.cancel()
    const ws = webSocket.createWebSocket()
    const session = new RelayHealth(new HarmonyCrypto(), link.code)
    return new Promise<string>((resolve, reject) => {
      let done = false
      let timeout = -1
      let waiting = true
      const finish = (name?: string): void => {
        if (done) return
        done = true
        clearTimeout(timeout)
        this.stop = undefined
        try {
          session.close()
        } catch {
          // A failed key cleanup must not leave the check pending.
          name = undefined
        }
        try {
          ws.close().catch(() => {})
        } catch {
          // The OS may already have released a failed socket.
        }
        if (name) resolve(name)
        else reject(new Error('Verification failed'))
      }
      const fail = (): void => finish()
      this.stop = fail
      timeout = setTimeout(fail, 20000)
      try {
        ws.on('error', () => fail())
        ws.on('close', () => fail())
        ws.on('open', (err) => {
          if (done) return
          if (err && err.code !== 0) return fail()
          try {
            ws.send(session.hello()).then((ok: boolean) => { if (!ok) fail() }).catch(fail)
          } catch {
            fail()
          }
        })
        ws.on('message', (err, data) => {
          if (done) return
          if (err && err.code !== 0) return fail()
          try {
            if (waiting && typeof data === 'string') {
              const frames = session.authenticate(data)
              waiting = false
              ws.send(frames.confirmation).then(async (ok: boolean) => {
                if (done) return
                if (!ok || !(await ws.send(frames.request.buffer as ArrayBuffer))) fail()
              }).catch(fail)
            } else if (!waiting && data instanceof ArrayBuffer) {
              const result = session.receive(new Uint8Array(data))
              if (result) finish(result)
            } else {
              fail()
            }
          } catch {
            fail()
          }
        })
        ws.connect(session.route(link.serverUrl)).then((ok: boolean) => {
          if (!ok) fail()
          if (done && ok) ws.close().catch(() => {})
        }).catch(fail)
      } catch {
        fail()
      }
    })
  }
}
