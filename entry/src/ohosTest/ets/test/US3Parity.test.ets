// US3（附件上传管线）对拍单测（D-017 机制，T033）。
//
// 「对拍」= 同一条输入分别喂给 RN v0.4.12 与鸿蒙侧的实现，比对输出。期望值不是
// 手写的猜测，而是在 Node 24 里**真实跑 RN v0.4.12 源码**得到的：
//
//   node --experimental-strip-types gen-us3-t033-parity.mjs
//     // 输出 us3-t033-parity.json（本表期望值唯一来源）
//     // upload.ts / photo-bytes.ts / staged-send.ts / image-cache.ts 零剥离直跑
//     // （import 全为 erasable type 或纯函数模块）。
//
// 覆盖：upload 四用例语义（≤256KiB 1-RTT 二进制快速路径 + 进度、多分块流式 +
// `bot/conflict`+`expectedOffset` 续传一次 + 拼装字节逐位一致、中途取消 +
// `stage-upload-abort` 补删 + AbortError、旧主机 `stage-file` 回退）；photo-bytes
// 全向量（MIME 归一小写、无垫号补齐/已带 `=` 原样收、空白剔除、base64 拒收、
// 文本先算 size 超限不解码、svg/纯文本/外链 unavailable）；文档上限
// （`checkDocumentCount` ≤20、21 抛 zh 文案）与 `probeDocumentStaging`
// （bot/invalid=支持、bot/refused/bot/unavailable/不报错=不支持）；
// `sanitizeAttachmentName`（路径剥离、控制字符、空/./.. 回退 `upload.bin`、
// 255 截断保扩展名、超长扩展名不保）；`formatBytes` 10 向量；staged-send
// （同主机串行、失败不断链、异主机并行）；image-cache（在途去重 6/8 次调用、
// 有界并发 ≤3、LRU 命中零 RPC、`knownRev` 条件请求 unchanged 原地复用同一条目、
// 条件请求在途被逐出后不带 knownRev 干净重取、分块回包拼装、
// `photoFromCachedImage` 原生 data URI 路径）。
//
// 已知等价差异（RN 行为记录在案，不进断言）：
// - transfer-hold 不移植（T026 决策）：RN `hasActiveTransferHolds` 断言剥掉；
//   上传期间链路保持由 `queueStagedSend`（StagedSend.ets）+ TeamStore 常连保证。
// - 大字节数组的对拍口径：RN 用 `Buffer.concat` + `deepEqual`；本表用
//   长度 + FNV-1a 哈希（与生成器同款算法，RN 侧哈希已嵌入断言）+ 确定性
//   字节源的逐位比对（mismatch 计数），三重等价。
// - image-cache 的 Blob URL/Web 变体（canUseBlobUrls/revokeOrDefer/retainImageEntry
//   的 refCount 语义）不进对拍：鸿蒙与 RN 原生一致恒走内存 data URI
//   （D-029 平台差异）；RN 测试的 Web Blob 用例（`blob:` 条目）跳过。
// - `maxActive` 断言 `<= 3`（RN 断言同款）；RN 侧实测观察值 3 记录在 JSON。

import { describe, it, expect } from '@ohos/hypium';
import { util } from '@kit.ArkTS';
import {
  FileApi, PickedAttachment, UploadOptions, UploadedStage, StageUploadAbortParams,
  UPLOAD_CHUNK_BYTES, MAX_PHOTO_BYTES, sanitizeAttachmentName, formatBytes,
  photoFromDataUri, PhotoRead
} from '../../../main/ets/data/api/FileApi';
import { ApiEnv, ApiError, BinaryAnswer, RawCaller, RawBinaryCaller } from '../../../main/ets/data/api/Rpc';
import { at, asRecord } from '../../../main/ets/data/Parse';
import { LinkAbortSignal } from '../../../main/ets/link/Abort';
import { queueStagedSend } from '../../../main/ets/data/StagedSend';
import { checkDocumentCount, MAX_DOCUMENTS, probeDocumentStaging } from '../../../main/ets/common/FilePick';
import {
  fetchChatImage, fetchMarkdownImage, clearAllImageCaches, previewImageCache,
  photoFromCachedImage, CachedImage, MarkdownImageRequest
} from '../../../main/ets/services/ImageCache';

// ---------------------------------------------------------------- helpers

/** RN `TextEncoder().encode()` 的 ASCII 等价物（本表所有载荷都是 ASCII）。 */
function asciiBytes(text: string): Uint8Array {
  const out: Uint8Array = new Uint8Array(text.length);
  for (let i: number = 0; i < text.length; i += 1) {
    out[i] = text.charCodeAt(i) & 0xff;
  }
  return out;
}

function repeated(ch: string, count: number): string {
  let out: string = '';
  for (let i: number = 0; i < count; i += 1) {
    out += ch;
  }
  return out;
}

/** 32 位乘法的 ArkTS 替身（ArkTS 无 `Math.imul`；与生成器同款 FNV-1a 哈希）。 */
function imul32(a: number, b: number): number {
  const al: number = a & 0xffff;
  const ah: number = (a >>> 16) & 0xffff;
  const bl: number = b & 0xffff;
  const bh: number = (b >>> 16) & 0xffff;
  const ll: number = al * bl;
  const m: number = ((al * bh) + (ah * bl)) & 0xffff;
  return (ll + (m << 16)) >>> 0;
}

function fnv1a(bytes: Uint8Array | undefined): number {
  if (bytes === undefined) {
    return 0;
  }
  let h: number = 0x811c9dc5;
  for (let i: number = 0; i < bytes.byteLength; i += 1) {
    h = (h ^ bytes[i]) >>> 0;
    h = imul32(h, 0x01000193);
  }
  return h >>> 0;
}

function concatBytes(parts: Uint8Array[]): Uint8Array {
  let total: number = 0;
  for (const part of parts) {
    total += part.byteLength;
  }
  const out: Uint8Array = new Uint8Array(total);
  let offset: number = 0;
  for (const part of parts) {
    out.set(part, offset);
    offset += part.byteLength;
  }
  return out;
}

/** RN upload.test.ts 的 `makeItem`：整段字节挂在 readSlice 上。 */
function makeItem(bytes: Uint8Array, kind: string, name: string): PickedAttachment {
  const item = new PickedAttachment();
  item.id = 'test-1';
  item.kind = kind;
  item.name = name;
  item.mediaType = kind === 'image' ? 'image/jpeg' : 'application/octet-stream';
  item.size = bytes.byteLength;
  item.readSlice = (offset: number, length: number): Promise<Uint8Array> => {
    const end: number = Math.min(bytes.byteLength, offset + length);
    return Promise.resolve(bytes.subarray(offset, end));
  };
  return item;
}

function makeEnv(call: RawCaller, callBinary: RawBinaryCaller | undefined): ApiEnv {
  const env = new ApiEnv();
  env.call = call;
  env.callBinary = callBinary;
  return env;
}

function binaryAnswer(value: Record<string, Object>, binary: Uint8Array | undefined): BinaryAnswer {
  const answer = new BinaryAnswer();
  answer.value = value;
  answer.binary = binary;
  return answer;
}

/** 只该走二进制路径时用的 JSON caller：走了就是实现错了。 */
function rejectCaller(message: string): RawCaller {
  return (_endpoint: string, _payload: Object): Promise<Object> => {
    return Promise.reject(new Error(message));
  };
}

function recStr(payload: Object, key: string): string {
  const value: Object | undefined = at(asRecord(payload), key);
  return typeof value === 'string' ? value as string : '';
}

function recNum(payload: Object, key: string, fallback: number): number {
  const value: Object | undefined = at(asRecord(payload), key);
  return typeof value === 'number' ? value as number : fallback;
}

function recBool(payload: Object, key: string): boolean {
  const value: Object | undefined = at(asRecord(payload), key);
  return typeof value === 'boolean' && value as boolean;
}

// ---------------------------------------------------------------- 用例

export default function us3ParityTest(): void {
  describe('US3Parity', () => {
    it('photoBytesMatchRn', 0, () => {
      expect(MAX_PHOTO_BYTES).assertEqual(8388608);

      // 1) 可用：MIME 归一小写、空白剔除、无垫号补齐、已带 `=` 原样收。
      const okUris: string[] = [
        'data:image/png;base64,QUJD',
        'data:image/JPEG;base64,QUJD\n',
        'data:image/png;base64,QUJ',
        'data:image/png;base64,QQ',
        'data:image/png;base64,QQ=='
      ];
      const okExpected: string[] = ['image/png|QUJD', 'image/jpeg|QUJD', 'image/png|QUJ=',
        'image/png|QQ==', 'image/png|QQ=='];
      for (let i: number = 0; i < okUris.length; i += 1) {
        const read: PhotoRead = photoFromDataUri(okUris[i]);
        const photo = read.photo;
        expect(photo !== undefined).assertTrue();
        if (photo !== undefined) {
          expect(`${photo.mime}|${photo.data}`).assertEqual(okExpected[i]);
        }
      }

      // 2) 内联 svg（无字节）/ 纯文本 / 外链：按原因拒绝。
      const noBytesUris: string[] = [
        'data:image/svg+xml,%3Csvg%2F%3E',
        'data:text/plain;base64,QUJD',
        'https://example.com/a.png'
      ];
      const noBytesExpected: string[] = ['no-bytes', 'not-an-image', 'not-an-image'];
      for (let i: number = 0; i < noBytesUris.length; i += 1) {
        const read: PhotoRead = photoFromDataUri(noBytesUris[i]);
        expect(read.photo === undefined).assertTrue();
        expect(read.unavailable).assertEqual(noBytesExpected[i]);
      }

      // 3) 空 / 纯空白 / 残缺垫号 / 非 base64：一概 no-bytes（RN photo-bytes.test.ts 全列表）。
      const badBodies: string[] = ['', '   ', '\n\t', '=', 'A', 'Q=JD', '====', 'QUJD=', 'QQ=', '*not base64*'];
      for (let i: number = 0; i < badBodies.length; i += 1) {
        const read: PhotoRead = photoFromDataUri(`data:image/png;base64,${badBodies[i]}`);
        expect(read.photo === undefined).assertTrue();
        expect(read.unavailable).assertEqual('no-bytes');
      }

      // 4) too-large：从文本先算 size，超限的根本不解码（输入两侧同公式重建）。
      const over: string = repeated('A', Math.ceil((MAX_PHOTO_BYTES + 1) / 3) * 4);
      const overRead: PhotoRead = photoFromDataUri(`data:image/png;base64,${over}`);
      expect(overRead.photo === undefined).assertTrue();
      expect(overRead.unavailable).assertEqual('too-large');
    });

    it('sanitizeAndFormatBytesMatchRn', 0, () => {
      // 5) sanitizeAttachmentName：路径剥离、控制字符、空/./.. 回退、255 截断保扩展名。
      const ctrl: string = 'ctrl' + String.fromCharCode(0) + 'char' + String.fromCharCode(31) + '.bin';
      const raws: string[] = [
        'photo.jpg',
        'a/b/c.txt',
        'C:\\Users\\me\\Report.docx',
        ctrl,
        '  trim.txt  ',
        '',
        '.',
        '..',
        'noext',
        'tail.',
        repeated('x', 300) + '.pdf',
        repeated('y', 300),
        repeated('z', 300) + '.' + repeated('w', 300)
      ];
      const expected: string[] = [
        'photo.jpg',
        'c.txt',
        'Report.docx',
        'ctrlchar.bin',
        'trim.txt',
        'upload.bin',
        'upload.bin',
        'upload.bin',
        'noext',
        'tail.',
        repeated('x', 251) + '.pdf',
        repeated('y', 255),
        repeated('z', 255)
      ];
      for (let i: number = 0; i < raws.length; i += 1) {
        expect(sanitizeAttachmentName(raws[i])).assertEqual(expected[i]);
      }

      // 6) formatBytes：含 RN upload.test.ts 的字面量断言（1536/2.5MB）。
      const sizes: number[] = [0, 512, 1023, 1024, 1536, 1024 * 1024,
        2.5 * 1024 * 1024, 16 * 1024 * 1024, -1, Number.NaN];
      const fmts: string[] = ['0 B', '512 B', '1023 B', '1 KB', '2 KB', '1.0 MB',
        '2.5 MB', '16.0 MB', '', ''];
      for (let i: number = 0; i < sizes.length; i += 1) {
        expect(formatBytes(sizes[i])).assertEqual(fmts[i]);
      }
    });

    it('documentLimitsMatchRn', 0, async () => {
      // 7) 文档 ≤20（RN documents.ts 的 MAX_DOCUMENTS）：20 过、21 抛 zh 文案。
      expect(MAX_DOCUMENTS).assertEqual(20);
      checkDocumentCount(20);
      let tooManyMessage: string = '';
      try {
        checkDocumentCount(21);
      } catch (error) {
        tooManyMessage = (error as Error).message;
      }
      expect(tooManyMessage).assertEqual('每条消息最多可发送 20 个文件');

      // 8) probeDocumentStaging（RN document-staging.test.ts）：
      //    bot/invalid = 支持；bot/refused / bot/unavailable = 不支持。
      const codes: string[] = ['bot/invalid', 'bot/refused', 'bot/unavailable'];
      const bits: string[] = [];
      for (const code of codes) {
        const supported: boolean = await probeDocumentStaging(
          (endpoint: string, _payload: Object): Promise<Object> => {
            expect(endpoint).assertEqual('stage-file');
            return Promise.reject(new ApiError(code, 'probe'));
          });
        bits.push(supported ? '1' : '0');
      }
      expect(bits.join('')).assertEqual('100');

      // 9) 不报错的老 host = 不支持（RN 同语义，整段收下了才不是 probe 命中）。
      const calm: boolean = await probeDocumentStaging(
        (_endpoint: string, _payload: Object): Promise<Object> => {
          const ok: Record<string, Object> = { 'id': 'staged-anyway' };
          return Promise.resolve(ok);
        });
      expect(calm).assertFalse();
    });

    it('uploadFastPathMatchesRn', 0, async () => {
      // 10) ≤256KiB：1-RTT 二进制快速路径，`final: true` 一次成（RN upload.test.ts 用例 1，
      //     剥 transfer-hold 断言）。
      const bytes: Uint8Array = new Uint8Array(12345);
      for (let i: number = 0; i < 12345; i += 1) {
        bytes[i] = (i * 11) & 0xff;
      }
      const endpoints: string[] = [];
      const progress: string[] = [];
      let finalFlag: boolean = false;
      let binaryLen: number = 0;
      let binaryHash: number = 0;
      const callBinary: RawBinaryCaller =
        (endpoint: string, payload: Object, binary: Uint8Array | undefined,
          _signal: LinkAbortSignal | undefined): Promise<BinaryAnswer> => {
          endpoints.push(endpoint);
          finalFlag = recBool(payload, 'final');
          binaryLen = binary !== undefined ? binary.byteLength : 0;
          binaryHash = fnv1a(binary);
          const value: Record<string, Object> = { 'id': 'staged-img-1', 'size': bytes.byteLength };
          return Promise.resolve(binaryAnswer(value, undefined));
        };
      const options = new UploadOptions();
      options.canChunkUpload = true;
      options.onProgress = (loaded: number, total: number): void => {
        progress.push(`${loaded}|${total}`);
      };
      const api = new FileApi(makeEnv(rejectCaller('expected binary path'), callBinary));
      const stage: UploadedStage = await api.uploadAttachment(makeItem(bytes, 'image', 'shot.jpg'), options);

      expect(endpoints.join(',')).assertEqual('stage-upload-start');
      expect(finalFlag).assertTrue();
      expect(binaryLen).assertEqual(12345);
      expect(binaryHash).assertEqual(2936566135);
      expect(progress.join(',')).assertEqual('12345|12345,12345|12345');
      expect(`${stage.id}|${stage.kind}|${stage.size}`).assertEqual('staged-img-1|image|12345');
    });

    it('uploadChunkConflictMatchesRn', 0, async () => {
      // 11) 多分块流式 + `bot/conflict`+`expectedOffset` 续传一次 + 进度 + 拼装逐位一致
      //     （RN upload.test.ts 用例 2）。
      const total: number = UPLOAD_CHUNK_BYTES * 2 + 5432;
      const source: Uint8Array = new Uint8Array(total);
      for (let i: number = 0; i < total; i += 1) {
        source[i] = (i * 17 + 1) & 0xff;
      }
      const received: Uint8Array[] = [];
      const progress: string[] = [];
      const offsetChecks: string[] = [];
      let offset: number = 0;
      let injectedConflict: boolean = false;
      let conflictCount: number = 0;
      const callBinary: RawBinaryCaller =
        (endpoint: string, payload: Object, binary: Uint8Array | undefined,
          _signal: LinkAbortSignal | undefined): Promise<BinaryAnswer> => {
          const bin: Uint8Array = binary !== undefined ? binary : new Uint8Array(0);
          if (endpoint === 'stage-upload-start') {
            received.push(bin);
            offset += bin.byteLength;
            const value: Record<string, Object> =
              { 'uploadId': 'u-1', 'offset': offset, 'chunkBytes': UPLOAD_CHUNK_BYTES, 'done': false };
            return Promise.resolve(binaryAnswer(value, undefined));
          }
          if (endpoint !== 'stage-upload-chunk') {
            const bad: Record<string, Object> = { 'unexpected': endpoint };
            return Promise.resolve(binaryAnswer(bad, undefined));
          }
          if (!injectedConflict) {
            injectedConflict = true;
            conflictCount += 1;
            const err = new ApiError('bot/conflict', 'offset mismatch');
            const details: Record<string, Object> = { 'expectedOffset': offset };
            err.details = details;
            return Promise.reject(err);
          }
          offsetChecks.push(`${recNum(payload, 'offset', -1)}`);
          received.push(bin);
          offset += bin.byteLength;
          if (recBool(payload, 'final')) {
            const value: Record<string, Object> =
              { 'id': 'staged-file-1', 'offset': offset, 'done': true, 'size': offset };
            return Promise.resolve(binaryAnswer(value, undefined));
          }
          const value2: Record<string, Object> = { 'uploadId': 'u-1', 'offset': offset, 'done': false };
          return Promise.resolve(binaryAnswer(value2, undefined));
        };
      const options = new UploadOptions();
      options.canChunkUpload = true;
      options.onProgress = (loaded: number, t: number): void => {
        progress.push(`${loaded}|${t}`);
      };
      const api = new FileApi(makeEnv(rejectCaller('expected binary path'), callBinary));
      const stage: UploadedStage = await api.uploadAttachment(makeItem(source, 'file', 'deck.pdf'), options);

      expect(conflictCount).assertEqual(1);
      expect(received.length).assertEqual(3);
      expect(offsetChecks.join(',')).assertEqual('262144,524288');
      const joined: Uint8Array = concatBytes(received);
      expect(joined.byteLength).assertEqual(529720);
      let mismatch: number = 0;
      for (let i: number = 0; i < joined.byteLength; i += 1) {
        if (joined[i] !== source[i]) {
          mismatch += 1;
        }
      }
      expect(mismatch).assertEqual(0);
      expect(fnv1a(joined)).assertEqual(53087453);
      expect(progress.join(',')).assertEqual('262144|529720,524288|529720,529720|529720');
      expect(`${stage.id}|${stage.kind}|${stage.size}`).assertEqual('staged-file-1|file|529720');
      expect(offset).assertEqual(529720);
    });

    it('uploadAbortMatchesRn', 0, async () => {
      // 12) 取消：AbortError + `stage-upload-abort` 补删 uploadId（RN upload.test.ts 用例 3）。
      const total: number = UPLOAD_CHUNK_BYTES * 2;
      const source: Uint8Array = new Uint8Array(total);
      for (let i: number = 0; i < total; i += 1) {
        source[i] = i & 0xff;
      }
      const controller: LinkAbortSignal = new LinkAbortSignal();
      const abortUploadIds: string[] = [];
      const progress: string[] = [];
      let rejectName: string = '';
      let rejectMessage: string = '';
      const call: RawCaller = (endpoint: string, payload: Object): Promise<Object> => {
        if (endpoint === 'stage-upload-abort') {
          const target = payload as StageUploadAbortParams;
          abortUploadIds.push(target.uploadId !== undefined ? target.uploadId as string : '');
        }
        const ok: Record<string, Object> = { 'aborted': true };
        return Promise.resolve(ok);
      };
      const callBinary: RawBinaryCaller =
        (_endpoint: string, _payload: Object, binary: Uint8Array | undefined,
          _signal: LinkAbortSignal | undefined): Promise<BinaryAnswer> => {
          controller.abort();
          const binLen: number = binary !== undefined ? binary.byteLength : 0;
          const value: Record<string, Object> = { 'uploadId': 'u-abort', 'offset': binLen, 'done': false };
          return Promise.resolve(binaryAnswer(value, undefined));
        };
      const options = new UploadOptions();
      options.canChunkUpload = true;
      options.signal = controller;
      options.onProgress = (loaded: number, t: number): void => {
        progress.push(`${loaded}|${t}`);
      };
      const api = new FileApi(makeEnv(call, callBinary));
      try {
        await api.uploadAttachment(makeItem(source, 'file', 'large.zip'), options);
        expect(false).assertTrue(); // RN assert.rejects：这里不该走到。
      } catch (error) {
        rejectName = (error as Error).name;
        rejectMessage = (error as Error).message;
      }
      await new Promise<void>((resolve: () => void) => {
        setTimeout(resolve, 10);
      });

      expect(abortUploadIds.length).assertEqual(1);
      expect(abortUploadIds.join(',')).assertEqual('u-abort');
      expect(rejectName).assertEqual('AbortError');
      expect(rejectMessage).assertEqual('Upload aborted');
      expect(progress.join(',')).assertEqual('262144|524288');
    });

    it('uploadLegacyMatchesRn', 0, async () => {
      // 13) 旧主机回退：canChunkUpload=false 整段 base64 走 `stage-file`（RN 用例 4）。
      const bytes: Uint8Array = asciiBytes('hello legacy host');
      const seen: string[] = [];
      const names: string[] = [];
      const progress: string[] = [];
      const call: RawCaller = (endpoint: string, payload: Object): Promise<Object> => {
        seen.push(endpoint);
        names.push(recStr(payload, 'name'));
        const ok: Record<string, Object> = { 'id': 'legacy-1' };
        return Promise.resolve(ok);
      };
      const options = new UploadOptions();
      options.canChunkUpload = false;
      options.onProgress = (loaded: number, t: number): void => {
        progress.push(`${loaded}|${t}`);
      };
      const api = new FileApi(makeEnv(call, undefined));
      const stage: UploadedStage = await api.uploadAttachment(makeItem(bytes, 'file', 'hi.txt'), options);

      expect(seen.join(',')).assertEqual('stage-file');
      expect(names.join(',')).assertEqual('hi.txt');
      expect(`${stage.id}|${stage.kind}|${stage.size}`).assertEqual('legacy-1|file|17');
      expect(progress.join(',')).assertEqual('8|17,17|17');
    });

    it('stagedSendMatchesRn', 0, async () => {
      // 14) 同主机串行、失败不断链、异主机并行（RN staged-send.test.ts）。
      const order: string[] = [];
      const releaser: Array<() => void> = [];
      const ready: Promise<void> = new Promise<void>((resolve: () => void) => {
        releaser.push(resolve);
      });
      const first: Promise<void> = queueStagedSend('t033-host-a', async (): Promise<void> => {
        order.push('first staging');
        await ready;
        order.push('first failed');
        throw new Error('send failed');
      });
      let firstRejectMessage: string = '';
      const firstTracker: Promise<void> = first.then((): void => {}, (error: Error): void => {
        firstRejectMessage = error.message;
      });
      const second: Promise<void> = queueStagedSend('t033-host-a', async (): Promise<void> => {
        order.push('second staging');
      });
      await queueStagedSend('t033-host-b', async (): Promise<void> => {
        order.push('other host');
      });
      expect(order.join(',')).assertEqual('first staging,other host');

      if (releaser.length > 0) {
        releaser[0]();
      }
      await firstTracker;
      await second;
      expect(order.join(',')).assertEqual('first staging,other host,first failed,second staging');
      expect(firstRejectMessage).assertEqual('send failed');
    });

    it('imageCacheDedupMatchesRn', 0, async () => {
      // 15) 在途去重 + 有界并发 3 + LRU 命中零 RPC（RN image-cache.test.ts 用例 1）。
      clearAllImageCaches();
      let active: number = 0;
      let maxActive: number = 0;
      let totalCalls: number = 0;
      const callBinary: RawBinaryCaller =
        (_endpoint: string, payload: Object, _binary: Uint8Array | undefined,
          _signal: LinkAbortSignal | undefined): Promise<BinaryAnswer> => {
          totalCalls += 1;
          active += 1;
          if (active > maxActive) {
            maxActive = active;
          }
          return new Promise<BinaryAnswer>((resolve: (answer: BinaryAnswer) => void) => {
            setTimeout((): void => {
              active -= 1;
              const value: Record<string, Object> = { 'mime': 'image/jpeg', 'preview': true };
              resolve(binaryAnswer(value, asciiBytes(`img:${recStr(payload, 'attachmentId')}`)));
            }, 15);
          });
        };
      // 6 张不同的图 + 2 张并发重复 = 8 个请求、6 次 RPC。
      const ids: string[] = ['a', 'b', 'c', 'd', 'e', 'f', 'a', 'b'];
      const pending: Array<Promise<string>> = [];
      for (const id of ids) {
        pending.push(fetchChatImage(rejectCaller('expected binary'), callBinary, 'sess-1', id, true));
      }
      const uris: string[] = await Promise.all(pending);

      expect(totalCalls).assertEqual(6);
      expect(maxActive <= 3).assertTrue();
      expect(uris[0] === uris[6]).assertTrue();
      expect(uris[1] === uris[7]).assertTrue();
      expect(previewImageCache.size()).assertEqual(6);

      // 16) 后续取图命中 LRU 缓存，零 RPC。
      await fetchChatImage(rejectCaller('unexpected'), callBinary, 'sess-1', 'a', true);
      expect(totalCalls).assertEqual(6);
      clearAllImageCaches();
    });

    it('imageCacheMarkdownRevMatchesRn', 0, async () => {
      // 17) `knownRev` 条件请求：unchanged 原地复用同一条目；在途被逐出后不带
      //     knownRev 干净重取（RN image-cache.test.ts 用例 2）。
      clearAllImageCaches();
      const payloads: Object[] = [];
      const callBinary: RawBinaryCaller =
        (_endpoint: string, payload: Object, _binary: Uint8Array | undefined,
          _signal: LinkAbortSignal | undefined): Promise<BinaryAnswer> => {
          payloads.push(payload);
          const knownRev: string = recStr(payload, 'knownRev');
          if (knownRev === '100:abc:p') {
            const value: Record<string, Object> =
              { 'mime': 'image/jpeg', 'unchanged': true, 'preview': true, 'rev': '100:abc:p' };
            return Promise.resolve(binaryAnswer(value, undefined));
          }
          const isPreview: boolean = recBool(payload, 'preview');
          const rev: string = isPreview ? '100:abc:p' : '100:abc';
          const value2: Record<string, Object> = { 'mime': 'image/jpeg', 'preview': isPreview, 'rev': rev };
          return Promise.resolve(binaryAnswer(value2, new Uint8Array([1, 2, 3, 4])));
        };
      const params1 = new MarkdownImageRequest();
      params1.sessionId = 's1';
      params1.path = './chart.png';
      params1.preview = true;
      const first: CachedImage | undefined =
        await fetchMarkdownImage(rejectCaller('expected binary'), callBinary, params1, 's1::./chart.png');
      expect(first === undefined).assertFalse();
      if (first !== undefined) {
        expect(first.isPreview === true).assertTrue();
        expect(first.rev).assertEqual('100:abc:p');
      }

      const params2 = new MarkdownImageRequest();
      params2.sessionId = 's1';
      params2.path = './chart.png';
      params2.preview = true;
      params2.knownRev = first !== undefined && first.rev !== undefined ? first.rev : '';
      const refreshed: CachedImage | undefined =
        await fetchMarkdownImage(rejectCaller('expected binary'), callBinary, params2, 's1::./chart.png');
      // unchanged 命中必须复用同一个缓存条目对象。
      expect(refreshed === first).assertTrue();
      expect(payloads.length).assertEqual(2);

      // 18) 条件请求在途时条目被逐出：不带 knownRev 重取，绝不把 unchanged 当坏图。
      clearAllImageCaches();
      const params3 = new MarkdownImageRequest();
      params3.sessionId = 's1';
      params3.path = './chart.png';
      params3.preview = true;
      params3.knownRev = '100:abc:p';
      const recovered: CachedImage | undefined =
        await fetchMarkdownImage(rejectCaller('expected binary'), callBinary, params3, 's1::./chart.png');
      expect(recovered === undefined).assertFalse();
      if (recovered !== undefined) {
        expect(recovered.uri !== undefined).assertTrue();
        expect(recovered.isPreview === true).assertTrue();
      }
      expect(payloads.length).assertEqual(4);
      clearAllImageCaches();
    });

    it('imageCacheChunksMatchRn', 0, async () => {
      // 19) 分块回包无缝拼装（RN image-cache.test.ts 用例 4）。
      clearAllImageCaches();
      const callBinary: RawBinaryCaller =
        (_endpoint: string, payload: Object, _binary: Uint8Array | undefined,
          _signal: LinkAbortSignal | undefined): Promise<BinaryAnswer> => {
          const offsetGiven: boolean = at(asRecord(payload), 'offset') !== undefined;
          if (!offsetGiven) {
            const value: Record<string, Object> =
              { 'mime': 'image/png', 'size': 7, 'nextOffset': 4, 'done': false };
            return Promise.resolve(binaryAnswer(value, new Uint8Array([1, 2, 3, 4])));
          }
          expect(recNum(payload, 'offset', -1)).assertEqual(4);
          const value2: Record<string, Object> =
            { 'mime': 'image/png', 'size': 7, 'nextOffset': 7, 'done': true };
          return Promise.resolve(binaryAnswer(value2, new Uint8Array([5, 6, 7])));
        };
      const uri: string =
        await fetchChatImage(rejectCaller('expected binary'), callBinary, 's-chunk', 'att-big', false);
      expect(uri.startsWith('data:image/png;base64,')).assertTrue();

      const helper: util.Base64Helper = new util.Base64Helper();
      const decoded: Uint8Array = helper.decodeSync(uri.substring('data:image/png;base64,'.length));
      const parts: string[] = [];
      for (let i: number = 0; i < decoded.byteLength; i += 1) {
        parts.push(`${decoded[i]}`);
      }
      expect(parts.join(',')).assertEqual('1,2,3,4,5,6,7');
      clearAllImageCaches();
    });

    it('imageCachePhotoExtractMatchesRn', 0, () => {
      // 20) photoFromCachedImage 原生 data URI 路径（RN 用例 5，剥 Web Blob 变体）。
      const nativeEntry = new CachedImage();
      nativeEntry.uri = 'data:image/png;base64,QUJD';
      nativeEntry.mime = 'image/png';
      nativeEntry.bytes = 4;
      nativeEntry.at = 1;
      const native = photoFromCachedImage(nativeEntry, 'shot.png');
      expect(native !== undefined).assertTrue();
      if (native !== undefined) {
        const name: string = native.name !== undefined ? native.name : '';
        expect(`${native.mime}|${native.data}|${name}`).assertEqual('image/png|QUJD|shot.png');
      }

      const httpsEntry = new CachedImage();
      httpsEntry.uri = 'https://example.com/a.png';
      httpsEntry.bytes = 0;
      httpsEntry.at = 1;
      expect(photoFromCachedImage(httpsEntry) === undefined).assertTrue();

      const emptyEntry = new CachedImage();
      emptyEntry.uri = 'data:image/png;base64,';
      emptyEntry.bytes = 0;
      emptyEntry.at = 1;
      expect(photoFromCachedImage(emptyEntry) === undefined).assertTrue();

      expect(photoFromCachedImage(undefined) === undefined).assertTrue();
    });
  });
}
