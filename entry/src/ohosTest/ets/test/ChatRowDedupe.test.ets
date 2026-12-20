// D-112 最小验证：`data/Outbox.ets` 的行身份 + 去重。
//
// 背景：会话页把「上翻页（older）」与「最新页」拼起来渲染。两者在分页边界上重叠、
// 或同一行被追加两次时，同一条消息会渲染成两个气泡。这里验证折叠规则：
//   · 同一行（seq / id 相同）出现两次 → 折叠成一条；
//   · 服务端两条独立记录（seq 不同）正文相同 → 两条都保留（真的发了两遍）；
//   · `steps` 行按回合号区分，不互相折叠。
import { describe, it, expect } from '@ohos/hypium';
import { ChatItem } from '../../../main/ets/data/Models';
import { chatRowIdentity, dedupeChatItems } from '../../../main/ets/data/Outbox';

function botItem(text: string, time: number, seq?: number): ChatItem {
  const item = new ChatItem();
  item.kind = 'bot';
  item.text = text;
  item.time = time;
  if (seq !== undefined) {
    item.seq = seq;
  }
  return item;
}

export default function chatRowDedupeTest(): void {
  describe('ChatRowDedupe', () => {
    it('sameSeqCollapses', 0, () => {
      const a = botItem('原因已经确认：接口服务本身正常', 1766000000000, 7);
      const b = botItem('原因已经确认：接口服务本身正常', 1766000000000, 7);
      const out = dedupeChatItems([a, b]);
      expect(out.length).assertEqual(1);
      expect(out[0] === a).assertTrue();
    });

    it('differentSeqKeepsBoth', 0, () => {
      const a = botItem('收到', 1766000000000, 7);
      const b = botItem('收到', 1766000000000, 8);
      const out = dedupeChatItems([a, b]);
      expect(out.length).assertEqual(2);
    });

    it('noIdentityFallsBackToBody', 0, () => {
      // 没有 seq / id：同一时间同一正文视为同一行（分页重叠的典型形态）。
      const a = botItem('明白，原因已经确认。', 1766000000000);
      const b = botItem('明白，原因已经确认。', 1766000000000);
      const out = dedupeChatItems([a, b]);
      expect(out.length).assertEqual(1);
      // 正文不同则保留。
      const c = botItem('我尚未改动任何配置。', 1766000000000);
      expect(dedupeChatItems([a, c]).length).assertEqual(2);
    });

    it('stepsSeparatedByTurn', 0, () => {
      const first = new ChatItem();
      first.kind = 'steps';
      first.turn = 1;
      const second = new ChatItem();
      second.kind = 'steps';
      second.turn = 2;
      expect(dedupeChatItems([first, second]).length).assertEqual(2);
      expect(chatRowIdentity(first) !== chatRowIdentity(second)).assertTrue();
    });

    it('localRowsUseLocalId', 0, () => {
      const a = new ChatItem();
      a.kind = 'user';
      a.text = 'hi';
      a.localId = 'l-1';
      const b = new ChatItem();
      b.kind = 'user';
      b.text = 'hi';
      b.localId = 'l-2';
      // 同一句话发两次（不同 localId）→ 两条都留。
      expect(dedupeChatItems([a, b]).length).assertEqual(2);
    });
  });
}
