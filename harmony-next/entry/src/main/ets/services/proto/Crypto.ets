import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Bytes } from './Bytes';

/**
 * Result of a freshly generated P-256 key pair. `pubSpki` is the DER encoded
 * SubjectPublicKeyInfo that the signaling server expects (base64 of it).
 */
export class EcdhKeyPair {
  priKey: cryptoFramework.PriKey;
  pubKey: cryptoFramework.PubKey;
  pubSpki: Uint8Array;

  constructor(priKey: cryptoFramework.PriKey, pubKey: cryptoFramework.PubKey, pubSpki: Uint8Array) {
    this.priKey = priKey;
    this.pubKey = pubKey;
    this.pubSpki = pubSpki;
  }
}

export class GcmResult {
  cipher: Uint8Array;
  tag: Uint8Array;

  constructor(cipher: Uint8Array, tag: Uint8Array) {
    this.cipher = cipher;
    this.tag = tag;
  }
}

function blob(data: Uint8Array): cryptoFramework.DataBlob {
  return { data: data };
}

function copyOf(data: Uint8Array): Uint8Array {
  const out = new Uint8Array(data.length);
  out.set(data);
  return out;
}

/**
 * Thin wrapper around HarmonyOS cryptoFramework with the exact primitives the
 * Osmium wire protocol needs. All methods are synchronous: the engine already
 * runs on a dedicated task and frame encryption must not allocate promises.
 */
export class Crypto {
  private static readonly SHA256_K: number[] = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5,
    0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
    0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc,
    0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7,
    0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3,
    0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5,
    0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
  ];

  private static rotr(value: number, bits: number): number {
    return ((value >>> bits) | (value << (32 - bits))) >>> 0;
  }

  /**
   * Pure ArkTS SHA-256. HarmonyOS 6.0.2 on the emulator exposes Md but the
   * synchronous digest throws 17630001, so the protocol relies on this
   * implementation instead of the platform one.
   */
  static sha256(data: Uint8Array): Uint8Array {
    const h: number[] = [
      0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
      0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
    ];
    const len = data.length;
    const bitLenHi = Math.floor(len / 0x20000000);
    const bitLenLo = (len << 3) >>> 0;
    const blocks = Math.floor((len + 9 + 63) / 64);
    const padded = new Uint8Array(blocks * 64);
    padded.set(data);
    padded[len] = 0x80;
    const tail = padded.length;
    padded[tail - 8] = (bitLenHi >>> 24) & 0xff;
    padded[tail - 7] = (bitLenHi >>> 16) & 0xff;
    padded[tail - 6] = (bitLenHi >>> 8) & 0xff;
    padded[tail - 5] = bitLenHi & 0xff;
    padded[tail - 4] = (bitLenLo >>> 24) & 0xff;
    padded[tail - 3] = (bitLenLo >>> 16) & 0xff;
    padded[tail - 2] = (bitLenLo >>> 8) & 0xff;
    padded[tail - 1] = bitLenLo & 0xff;

    const w: number[] = [];
    for (let i = 0; i < 64; i++) {
      w.push(0);
    }
    for (let off = 0; off < padded.length; off += 64) {
      for (let i = 0; i < 16; i++) {
        const p = off + i * 4;
        w[i] = ((padded[p] << 24) | (padded[p + 1] << 16) |
          (padded[p + 2] << 8) | padded[p + 3]) >>> 0;
      }
      for (let i = 16; i < 64; i++) {
        const s0 = Crypto.rotr(w[i - 15], 7) ^ Crypto.rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
        const s1 = Crypto.rotr(w[i - 2], 17) ^ Crypto.rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) >>> 0;
      }
      let a = h[0];
      let b = h[1];
      let c = h[2];
      let d = h[3];
      let e = h[4];
      let f = h[5];
      let g = h[6];
      let hh = h[7];
      for (let i = 0; i < 64; i++) {
        const s1 = Crypto.rotr(e, 6) ^ Crypto.rotr(e, 11) ^ Crypto.rotr(e, 25);
        const ch = (e & f) ^ (~e & g);
        const temp1 = (hh + s1 + ch + Crypto.SHA256_K[i] + w[i]) >>> 0;
        const s0 = Crypto.rotr(a, 2) ^ Crypto.rotr(a, 13) ^ Crypto.rotr(a, 22);
        const maj = (a & b) ^ (a & c) ^ (b & c);
        const temp2 = (s0 + maj) >>> 0;
        hh = g;
        g = f;
        f = e;
        e = (d + temp1) >>> 0;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) >>> 0;
      }
      h[0] = (h[0] + a) >>> 0;
      h[1] = (h[1] + b) >>> 0;
      h[2] = (h[2] + c) >>> 0;
      h[3] = (h[3] + d) >>> 0;
      h[4] = (h[4] + e) >>> 0;
      h[5] = (h[5] + f) >>> 0;
      h[6] = (h[6] + g) >>> 0;
      h[7] = (h[7] + hh) >>> 0;
    }

    const out = new Uint8Array(32);
    hilog.info(0x0000, 'OsmiumSha', 'compress ok');
    for (let i = 0; i < 8; i++) {
      out[i * 4] = (h[i] >>> 24) & 0xff;
      out[i * 4 + 1] = (h[i] >>> 16) & 0xff;
      out[i * 4 + 2] = (h[i] >>> 8) & 0xff;
      out[i * 4 + 3] = h[i] & 0xff;
    }
    return out;
  }

  static hmacSha256(key: Uint8Array, message: Uint8Array): Uint8Array {
    let normalized = key;
    if (normalized.length > 64) {
      normalized = Crypto.sha256(normalized);
    }
    const inner = new Uint8Array(64 + message.length);
    const outer = new Uint8Array(64 + 32);
    for (let i = 0; i < 64; i++) {
      const value = i < normalized.length ? normalized[i] : 0;
      inner[i] = value ^ 0x36;
      outer[i] = value ^ 0x5c;
    }
    inner.set(message, 64);
    outer.set(Crypto.sha256(inner), 64);
    return Crypto.sha256(outer);
  }

  static hkdfSha256(ikm: Uint8Array, salt: Uint8Array, info: Uint8Array, length: number): Uint8Array {
    const kdf = cryptoFramework.createKdf('HKDF|SHA256|EXTRACT_AND_EXPAND');
    const spec: cryptoFramework.HKDFSpec = {
      algName: 'HKDF',
      key: ikm,
      salt: salt,
      info: info,
      keySize: length
    };
    return copyOf(kdf.generateSecretSync(spec).data);
  }

  /** HKDF with the Osmium session label. */
  static deriveSessionKey(sharedSecret: Uint8Array, sessionToken: Uint8Array): Uint8Array {
    return Crypto.hkdfSha256(sharedSecret, sessionToken, Bytes.ascii('OSM1-SESSION-KEY-V1'), 32);
  }

  /** HMAC(master, UTF8(label)) — the per-direction AES-256-GCM subkey. */
  static deriveDirectionalSubkey(masterKey: Uint8Array, label: string): Uint8Array {
    return Crypto.hmacSha256(masterKey, Bytes.ascii(label));
  }

  static generateEcdhKeyPair(): EcdhKeyPair {
    const generator = cryptoFramework.createAsyKeyGenerator('ECC256');
    const pair = generator.generateKeyPairSync();
    const spki = copyOf(pair.pubKey.getEncoded().data);
    return new EcdhKeyPair(pair.priKey, pair.pubKey, spki);
  }

  static importPeerPublicKey(spki: Uint8Array): cryptoFramework.PubKey {
    const generator = cryptoFramework.createAsyKeyGenerator('ECC256');
    const pair = generator.convertKeySync(blob(spki), null);
    return pair.pubKey;
  }

  static ecdh(priKey: cryptoFramework.PriKey, peerSpki: Uint8Array): Uint8Array {
    const peer = Crypto.importPeerPublicKey(peerSpki);
    const algs: string[] = ['ECC', 'ECC256'];
    let lastError: Error | null = null;
    for (let i = 0; i < algs.length; i++) {
      try {
        const agreement = cryptoFramework.createKeyAgreement(algs[i]);
        return copyOf(agreement.generateSecretSync(priKey, peer).data);
      } catch (e) {
        lastError = e as Error;
        hilog.warn(0x0000, 'OsmiumCrypto', 'key agreement %{public}s failed: %{public}s',
          algs[i], (e as Error).message);
      }
    }
    throw lastError === null ? new Error('ECC 密钥协商失败') : lastError;
  }

  static aesGcmEncrypt(key: Uint8Array, nonce: Uint8Array, aad: Uint8Array,
    plain: Uint8Array): GcmResult {
    const keyGen = cryptoFramework.createSymKeyGenerator('AES256');
    const symKey = keyGen.convertKeySync(blob(key));
    const spec: cryptoFramework.GcmParamsSpec = {
      algName: 'GcmParamsSpec',
      iv: blob(nonce),
      aad: blob(aad),
      authTag: blob(new Uint8Array(16))
    };
    const cipher = cryptoFramework.createCipher('AES256|GCM|NoPadding');
    cipher.initSync(cryptoFramework.CryptoMode.ENCRYPT_MODE, symKey, spec);
    const body = plain.length > 0 ? copyOf(cipher.updateSync(blob(plain)).data) : new Uint8Array(0);
    const tag = copyOf(cipher.doFinalSync(null).data);
    return new GcmResult(body, tag);
  }

  static aesGcmDecrypt(key: Uint8Array, nonce: Uint8Array, aad: Uint8Array,
    cipherText: Uint8Array, tag: Uint8Array): Uint8Array {
    const keyGen = cryptoFramework.createSymKeyGenerator('AES256');
    const symKey = keyGen.convertKeySync(blob(key));
    const spec: cryptoFramework.GcmParamsSpec = {
      algName: 'GcmParamsSpec',
      iv: blob(nonce),
      aad: blob(aad),
      authTag: blob(tag)
    };
    const cipher = cryptoFramework.createCipher('AES256|GCM|NoPadding');
    cipher.initSync(cryptoFramework.CryptoMode.DECRYPT_MODE, symKey, spec);
    const body = cipherText.length > 0 ? copyOf(cipher.updateSync(blob(cipherText)).data) : new Uint8Array(0);
    cipher.doFinalSync(null);
    return body;
  }

  static randomBytes(length: number): Uint8Array {
    const out = new Uint8Array(length);
    const rand = cryptoFramework.createRandom();
    const generated = rand.generateRandomSync(length);
    out.set(generated.data.subarray(0, length));
    return out;
  }
}
