import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Bytes } from './Bytes';
import { Crypto } from './Crypto';
import { SignalClient } from './SignalClient';
import { UdpTransport } from './UdpTransport';
import { WireCodec } from './Wire';

const DOMAIN: number = 0x0000;
const TAG: string = 'OsmiumProto';

class SelfTestResult {
  name: string = '';
  ok: boolean = false;
  detail: string = '';

  constructor(name: string, ok: boolean, detail: string) {
    this.name = name;
    this.ok = ok;
    this.detail = detail;
  }
}

/**
 * Runs deterministic vectors against the HarmonyOS crypto stack so protocol
 * bugs are caught before this code talks to a real host.
 */
export class ProtocolSelfTest {
  static run(): void {
    const results: SelfTestResult[] = [];
    results.push(ProtocolSelfTest.checkModules());
    results.push(ProtocolSelfTest.checkBase64());
    results.push(ProtocolSelfTest.checkSha256());
    results.push(ProtocolSelfTest.checkHmac());
    results.push(ProtocolSelfTest.checkHkdf());
    results.push(ProtocolSelfTest.checkGcmEmpty());
    results.push(ProtocolSelfTest.checkGcmBlock());
    results.push(ProtocolSelfTest.checkEcdh());
    for (let i = 0; i < results.length; i++) {
      const r = results[i];
      hilog.info(DOMAIN, TAG, '%{public}s: %{public}s %{public}s',
        r.name, r.ok ? 'PASS' : 'FAIL', r.detail);
    }
  }

  private static checkModules(): SelfTestResult {
    try {
      const codec = new WireCodec(new Uint8Array(32), new Uint8Array(32),
        new Uint8Array(4), 1);
      const frame = codec.decode(new Uint8Array(0));
      const udp = new UdpTransport();
      const signal = new SignalClient('123456789', 'secretsecretsecret', 'test', '');
      const ok = frame === null && udp !== null && signal !== null;
      return new SelfTestResult('modules', ok, 'ok');
    } catch (e) {
      return new SelfTestResult('modules', false, 'exception');
    }
  }

  private static checkBase64(): SelfTestResult {
    try {
      const encoded = Bytes.base64(Bytes.utf8('hello'));
      const decoded = Bytes.utf8Text(Bytes.fromBase64(encoded));
      return new SelfTestResult('base64', encoded === 'aGVsbG8=' && decoded === 'hello', encoded);
    } catch (e) {
      return new SelfTestResult('base64', false, 'exception');
    }
  }

  private static describe(e: Object): string {
    const err = e as BusinessError;
    const code = err === null || err === undefined || err.code === undefined ? -1 : err.code;
    const message = err === null || err === undefined ? '' : err.message;
    return 'exception code=' + code.toString() + ' ' + (message === undefined ? '' : message);
  }

  private static checkSha256(): SelfTestResult {
    try {
      const input = Bytes.utf8('abc');
      const digestBytes = Crypto.sha256(input);
      const digest = Bytes.hex(digestBytes, false);
      const expected = 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad';
      return new SelfTestResult('sha256', digest === expected, digest);
    } catch (e) {
      return new SelfTestResult('sha256', false, ProtocolSelfTest.describe(e as Object));
    }
  }

  private static checkHmac(): SelfTestResult {
    try {
      const digest = Bytes.hex(Crypto.hmacSha256(Bytes.utf8('key'),
        Bytes.utf8('The quick brown fox jumps over the lazy dog')), false);
      const expected = 'f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8';
      return new SelfTestResult('hmac-sha256', digest === expected, digest);
    } catch (e) {
      return new SelfTestResult('hmac-sha256', false, ProtocolSelfTest.describe(e as Object));
    }
  }

  private static checkHkdf(): SelfTestResult {
    try {
      const ikm = new Uint8Array(22);
      ikm.fill(0x0b);
      const salt = Bytes.fromHex('000102030405060708090a0b0c');
      const info = Bytes.fromHex('f0f1f2f3f4f5f6f7f8f9');
      const okm = Bytes.hex(Crypto.hkdfSha256(ikm, salt, info, 42), false);
      const expected = '3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf' +
        '34007208d5b887185865';
      return new SelfTestResult('hkdf-sha256', okm === expected, okm);
    } catch (e) {
      return new SelfTestResult('hkdf-sha256', false, 'exception');
    }
  }

  private static checkGcmEmpty(): SelfTestResult {
    try {
      const key = new Uint8Array(32);
      const nonce = new Uint8Array(12);
      const result = Crypto.aesGcmEncrypt(key, nonce, new Uint8Array(0), new Uint8Array(0));
      const tag = Bytes.hex(result.tag, false);
      const expected = '530f8afbc74536b9a963b4f1c4cb738b';
      return new SelfTestResult('aes-gcm-empty', tag === expected, tag);
    } catch (e) {
      return new SelfTestResult('aes-gcm-empty', false, 'exception');
    }
  }

  private static checkGcmBlock(): SelfTestResult {
    try {
      const key = new Uint8Array(32);
      const nonce = new Uint8Array(12);
      const plain = new Uint8Array(16);
      const result = Crypto.aesGcmEncrypt(key, nonce, new Uint8Array(0), plain);
      const cipherHex = Bytes.hex(result.cipher, false);
      const tagHex = Bytes.hex(result.tag, false);
      const expectedCipher = 'cea7403d4d606b6e074ec5d3baf39d18';
      const expectedTag = 'd0d1c8a799996bf0265b98b5d48ab919';
      const ok = cipherHex === expectedCipher && tagHex === expectedTag;
      return new SelfTestResult('aes-gcm-block', ok, cipherHex + ' / ' + tagHex);
    } catch (e) {
      return new SelfTestResult('aes-gcm-block', false, 'exception');
    }
  }

  private static checkEcdh(): SelfTestResult {
    try {
      const a = Crypto.generateEcdhKeyPair();
      const b = Crypto.generateEcdhKeyPair();
      const secretA = Crypto.ecdh(a.priKey, b.pubSpki);
      const secretB = Crypto.ecdh(b.priKey, a.pubSpki);
      const ok = secretA.length === 32 && Bytes.equal(secretA, secretB) && a.pubSpki.length > 80;
      return new SelfTestResult('ecdh-p256', ok,
        'spki=' + a.pubSpki.length.toString() + ' secret=' + secretA.length.toString());
    } catch (e) {
      return new SelfTestResult('ecdh-p256', false, 'exception');
    }
  }
}
