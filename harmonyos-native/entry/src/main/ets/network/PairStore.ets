import asset from '@ohos.security.asset'
import { BusinessError } from '@kit.BasicServicesKit'
import { PairingLink, parsePairingLink } from '../model/PairingLink'

function storeError(): Error {
  return new Error('Pairing storage operation failed')
}

// The alias and validated pairing URI contain only printable ASCII.
function asciiBytes(text: string): Uint8Array {
  const bytes = new Uint8Array(text.length)
  for (let i = 0; i < text.length; i++) {
    bytes[i] = text.charCodeAt(i)
  }
  return bytes
}

function pairingAsset(): asset.AssetMap {
  const attributes = new Map<asset.Tag, asset.Value>()
  attributes.set(asset.Tag.ALIAS, asciiBytes('alma.pairing.v1'))
  return attributes
}

function sameLink(actual: PairingLink | undefined, expected: PairingLink): boolean {
  return actual !== undefined && actual.serverUrl === expected.serverUrl &&
    actual.code === expected.code && actual.host === expected.host
}

export class PairStore {
  async load(): Promise<PairingLink | undefined> {
    try {
      const query = pairingAsset()
      query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL)
      const rows = await asset.query(query)
      if (rows.length === 0) return undefined
      if (rows.length !== 1) throw storeError()
      const secret = rows[0].get(asset.Tag.SECRET)
      if (!(secret instanceof Uint8Array)) throw storeError()
      try {
        let raw = ''
        for (let i = 0; i < secret.length; i++) {
          raw += String.fromCharCode(secret[i])
        }
        const link = parsePairingLink(raw)
        if (!link) throw storeError()
        return link
      } finally {
        secret.fill(0)
      }
    } catch (error) {
      if ((error as BusinessError).code === asset.ErrorCode.NOT_FOUND) return undefined
      throw storeError()
    }
  }

  async save(link: PairingLink): Promise<void> {
    try {
      const raw = `alma://connect?u=${encodeURIComponent(link.serverUrl)}&k=${encodeURIComponent(link.code)}&e2e=1`
      const expected = parsePairingLink(raw)
      if (!expected || !sameLink(expected, link)) throw storeError()

      const attributes = pairingAsset()
      attributes.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_UNLOCKED)
      attributes.set(asset.Tag.SYNC_TYPE, asset.SyncType.NEVER)
      attributes.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE)
      const secret = asciiBytes(raw)
      try {
        attributes.set(asset.Tag.SECRET, secret)
        await asset.add(attributes)
      } finally {
        secret.fill(0)
      }
      if (!sameLink(await this.load(), expected)) throw storeError()
    } catch {
      throw storeError()
    }
  }

  async forget(): Promise<void> {
    try {
      await asset.remove(pairingAsset())
    } catch (error) {
      if ((error as BusinessError).code !== asset.ErrorCode.NOT_FOUND) throw storeError()
    }
  }
}
