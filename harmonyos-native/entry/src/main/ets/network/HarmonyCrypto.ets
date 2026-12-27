import { cryptoFramework as cf } from '@kit.CryptoArchitectureKit'
import { util } from '@kit.ArkTS'
import { RelayPrimitives, joinBytes } from '../model/RelayHealth'

// DER SubjectPublicKeyInfo header for id-ecPublicKey + prime256v1, uncompressed point.
const SPKI = new Uint8Array([0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d,
  0x02, 0x01, 0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07, 0x03, 0x42, 0x00])

export class HarmonyCrypto implements RelayPrimitives {
  private readonly generator = cf.createAsyKeyGenerator('ECC256')
  private readonly pair = this.generator.generateKeyPairSync()
  private readonly codec = new util.Base64Helper()
  readonly nonce = cf.createRandom().generateRandomSync(16).data
  readonly publicPoint: Uint8Array

  constructor() {
    const der = this.pair.pubKey.getEncoded().data
    if (der.length !== SPKI.length + 65 || der[SPKI.length] !== 4 ||
      !SPKI.every((b: number, i: number) => der[i] === b)) {
      this.dispose()
      throw new Error('Unsupported key encoding')
    }
    this.publicPoint = der.slice(SPKI.length)
  }

  encode(text: string): Uint8Array {
    return util.TextEncoder.create('utf-8').encodeInto(text)
  }

  decode(data: Uint8Array): string {
    return util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(data)
  }

  base64(data: Uint8Array): string {
    return this.codec.encodeToStringSync(data).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
  }

  unbase64(text: string): Uint8Array {
    if (!/^[a-zA-Z0-9_-]*$/.test(text) || text.length % 4 === 1) throw new Error('Invalid encoding')
    if (!text) return new Uint8Array(0)
    return this.codec.decodeSync(text.replace(/-/g, '+').replace(/_/g, '/') + '='.repeat((4 - text.length % 4) % 4))
  }

  digest(data: Uint8Array): Uint8Array {
    try {
      const md = cf.createMd('SHA256')
      md.updateSync({ data: data })
      return md.digestSync().data
    } catch {
      throw new Error('Digest unavailable')
    }
  }

  agree(point: Uint8Array): Uint8Array {
    try {
      const peer = this.generator.convertKeySync({ data: joinBytes([SPKI, point]) }, null)
      return cf.createKeyAgreement('ECC256').generateSecretSync(this.pair.priKey, peer.pubKey).data
    } catch {
      throw new Error('Key agreement failed')
    }
  }

  derive(secret: Uint8Array, salt: Uint8Array, info: Uint8Array, length: number): Uint8Array {
    const params: cf.HKDFSpec = { algName: 'HKDF', key: secret, salt: salt, info: info, keySize: length }
    try {
      return cf.createKdf('HKDF|SHA256|EXTRACT_AND_EXPAND').generateSecretSync(params).data
    } catch {
      throw new Error('Key derivation failed')
    }
  }

  private crypt(key: Uint8Array, iv: Uint8Array, input: Uint8Array, encrypt: boolean): Uint8Array {
    const params: cf.GcmParamsSpec = {
      algName: 'GcmParamsSpec', iv: { data: iv }, aad: { data: new Uint8Array(0) },
      authTag: { data: encrypt ? new Uint8Array(16) : input.slice(-16) }
    }
    let sym: cf.SymKey | undefined = undefined
    try {
      sym = cf.createSymKeyGenerator('AES256').convertKeySync({ data: key })
      const cipher = cf.createCipher('AES256|GCM|NoPadding')
      cipher.initSync(encrypt ? cf.CryptoMode.ENCRYPT_MODE : cf.CryptoMode.DECRYPT_MODE, sym, params)
      const output = cipher.updateSync({ data: encrypt ? input : input.slice(0, -16) })
      // Authentication is completed by doFinalSync; never consume plaintext before it.
      const tail = cipher.doFinalSync(null)
      return encrypt ? joinBytes([output.data, tail.data]) : output.data
    } catch {
      throw new Error('Authenticated encryption failed')
    } finally {
      if (sym) sym.clearMem()
    }
  }

  seal(key: Uint8Array, iv: Uint8Array, plain: Uint8Array): Uint8Array {
    return this.crypt(key, iv, plain, true)
  }

  open(key: Uint8Array, iv: Uint8Array, sealed: Uint8Array): Uint8Array {
    return this.crypt(key, iv, sealed, false)
  }

  dispose(): void {
    this.pair.priKey.clearMem()
  }
}
