// 纯函数对拍（D-017）。
//
// 「对拍」= 同一条输入分别喂给 RN 与鸿蒙侧的实现，比对输出。
// 期望值不是手写的猜测，而是**在 Node 里真实跑 RN 源码**得到的：
//
//   node -e "require('./ds-bot/src/client/characters.js')"          // 角色/形状/颜色派生
//   node -e "require('./ds-bot/src/client/inks.js')"                // 墨色双档表
//   node --experimental-strip-types -e "import('./mobile/src/team/notifications.ts')"  // 深链
//   node --experimental-strip-types -e "import('./mobile/src/screens/chat/enter-key.ts')" // 回车
//
// 覆盖：角色派生（23 个 id）、墨色表（19 档 × 浅/深）、深链解析、回车语义、
// 长文标记与目标摊平、Markdown 块级/行内切分。
//
// 有意偏离 RN 的地方在用例里就地注明 `偏离`，并与 `docs/migration/04-divergence-log.md` 对齐。

import { describe, it, expect } from '@ohos/hypium';
import {
  fnv1a, defaultShape, defaultColor, resolveShape, shapeId, hasShape, inkOf, isGradientColor,
  isHexColor, lookShape, lookColor, PICKER_SHAPES, PICKER_COLUMNS, FALLBACK_SHAPE
} from '../../../main/ets/common/Characters';
import {
  parseOpenChatUrl, isPairLink, isOpenLink, pairOfferOf, queryParam, OpenChatLink
} from '../../../main/ets/common/DeepLink';
import { enterMode, sendsOnEnter } from '../../../main/ets/common/EnterKey';
import { stripLongNote, wholeFileOf, fileTargetOf } from '../../../main/ets/data/LongFile';
import { ChatFileRef, ChatItem } from '../../../main/ets/data/Models';
import { tokenizeBlocks, tokenizeInline, MdBlock, InlineSeg } from '../../../main/ets/view/Markdown';
import { ENTER_FOLLOW, ENTER_NEWLINE, ENTER_SEND } from '../../../main/ets/data/Models';
import { docxBodyToMarkdown } from '../../../main/ets/common/DocxText';
import { isDocxName, readDocxMarkdown } from '../../../main/ets/services/DocxPreview';
import { zlib } from '@kit.BasicServicesKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { abilityDelegatorRegistry } from '@kit.TestKit';

/** 表格单元格分隔符（`view/Markdown.ets` 的 `CELL_SEP`）。 */
const CELL_SEP: string = '\u0002';

class RosterRow {
  id: string;
  shape: string;
  color: string;
  hash: number;

  constructor(id: string, shape: string, color: string, hash: number) {
    this.id = id;
    this.shape = shape;
    this.color = color;
    this.hash = hash;
  }
}

// `characters.js` 的 `defaultShape` / `defaultColor` / `fnv1a` 实测值（23 个 id）。
const ROSTER_ROWS: RosterRow[] = [
  new RosterRow('whale', 'cloud', 'red', 1728053750),
  new RosterRow('star', 'peanut', 'violet', 3510316913),
  new RosterRow('moon', 'cloud', 'yellow', 4052004416),
  new RosterRow('cloud', 'bloom', 'cyan', 449227134),
  new RosterRow('spark', 'bloom', 'yellow', 1060053354),
  new RosterRow('bear', 'bunny', 'orange', 2320649299),
  new RosterRow('puppy', 'bunny', 'orange', 1241138949),
  new RosterRow('kitty', 'puppy', 'magenta', 2959015424),
  new RosterRow('bunny', 'kitty', 'cyan', 3711708383),
  new RosterRow('octopus', 'star', 'orange', 3200232206),
  new RosterRow('sprout', 'puppy', 'cyan', 2546266832),
  new RosterRow('bloom', 'gumdrop', 'orange', 3840843484),
  new RosterRow('acorn', 'cloud', 'red', 3320859334),
  new RosterRow('squircle', 'moon', 'blue', 299812455),
  new RosterRow('gumdrop', 'gumdrop', 'magenta', 45969321),
  new RosterRow('peanut', 'moon', 'yellow', 2396876944),
  new RosterRow('saucer', 'spark', 'green', 3068998518),
  new RosterRow('beacon', 'bunny', 'green', 1568825369),
  new RosterRow('pebbles', 'spark', 'blue', 772007658),
  new RosterRow('plus', 'star', 'green', 3299722869),
  new RosterRow('magnet', 'star', 'yellow', 3835839),
  new RosterRow('ring', 'moon', 'cyan', 4149934955),
  new RosterRow('gem', 'bear', 'red', 1527558748)
];

class InkRow {
  name: string;
  light: string;
  dark: string;

  constructor(name: string, light: string, dark: string) {
    this.name = name;
    this.light = light;
    this.dark = dark;
  }
}

// `inks.js` 的 `INKS` 表实测值：`[浅色, 深色]`。
const INK_ROWS: InkRow[] = [
  new InkRow('deepseek', '#4D6BFE', '#6A84FF'),
  new InkRow('charcoal', '#141416', '#F1F2F4'),
  new InkRow('graphite', '#2D2D2D', '#D6D6DA'),
  new InkRow('rose', '#EC2F6B', '#FF5A7A'),
  new InkRow('sky', '#0AA8D6', '#2EE6E0'),
  new InkRow('tangerine', '#FF6900', '#FF8A2E'),
  new InkRow('cobalt', '#082DFF', '#5C78FF'),
  new InkRow('black', '#000000', '#FFFFFF'),
  new InkRow('brown', '#9A6B44', '#7C5332'),
  new InkRow('red', '#FF3E51', '#E02135'),
  new InkRow('orange', '#FF6B1A', '#FF5E00'),
  new InkRow('yellow', '#FFB020', '#F59E0B'),
  new InkRow('green', '#10B981', '#059669'),
  new InkRow('cyan', '#06B6D4', '#0891B2'),
  new InkRow('blue', '#2563EB', '#3B82F6'),
  new InkRow('violet', '#8B5CF6', '#7C3AED'),
  new InkRow('magenta', '#F43F85', '#E11D74'),
  new InkRow('gray', '#8A8F98', '#6E737B'),
  new InkRow('aurora', '#00B8D4', '#2EE6E0')
];

class LinkCase {
  uri: string;
  /** 空串表示 RN 回 `null`（= 这里的 `undefined`）。 */
  kind: string;
  id: string;
  host: string;

  constructor(uri: string, kind: string, id: string, host: string) {
    this.uri = uri;
    this.kind = kind;
    this.id = id;
    this.host = host;
  }
}

// `mobile/src/team/notifications.ts` 的 `parseOpenChatUrl` 实测输出。
const LINK_CASES: LinkCase[] = [
  new LinkCase('dsbot://open?kind=bot&id=b1', 'bot', 'b1', ''),
  new LinkCase('dsbot://open?kind=room&id=r1&host=h1', 'room', 'r1', 'h1'),
  new LinkCase('dsbot://open?kind=needs', 'needs', '', ''),
  new LinkCase('dsbot://pair?code=123', '', '', ''),
  new LinkCase('dsbot://open?kind=bot', '', '', ''),
  new LinkCase('dsbot://openx?kind=bot&id=1', '', '', ''),
  new LinkCase('dsbot://open/extra?kind=bot&id=9', 'bot', '9', ''),
  new LinkCase('DSBOT://open?kind=bot&id=1', '', '', ''),
  new LinkCase('dsbot://open?kind=bot&id=a%20b', 'bot', 'a b', ''),
  new LinkCase('dsbot://open?kind=bot&id=a+b', 'bot', 'a b', ''),
  new LinkCase('dsbot://open?kind=bot&id=1&host=', 'bot', '1', ''),
  new LinkCase('https://x/dsbot://open?kind=bot&id=1', '', '', '')
];

function fileRef(name: string, attachmentId: string, seq: number | undefined): ChatFileRef {
  const ref = new ChatFileRef();
  ref.name = name;
  if (attachmentId.length > 0) {
    ref.attachmentId = attachmentId;
  }
  ref.seq = seq;
  return ref;
}

/** 最小可用的 docx 正文（WordprocessingML）：一个一级标题、一段带换行的正文、一张两行的表。 */
const DOCX_XML: string =
  '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
  '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>' +
  '<w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>标题一</w:t></w:r></w:p>' +
  '<w:p><w:r><w:t>第一段</w:t></w:r><w:r><w:br/><w:t>换行后</w:t></w:r></w:p>' +
  '<w:tbl>' +
  '<w:tr><w:tc><w:p><w:r><w:t>甲</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>乙</w:t></w:r></w:p></w:tc></w:tr>' +
  '<w:tr><w:tc><w:p><w:r><w:t>1</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>2</w:t></w:r></w:p></w:tc></w:tr>' +
  '</w:tbl>' +
  '<w:p><w:r><w:t></w:t></w:r></w:p>' +
  '</w:body></w:document>';

function writeText(path: string, text: string): void {
  const file = fs.openSync(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
  fs.writeSync(file.fd, text);
  fs.closeSync(file);
}

export default function parityTest() {
  describe('CharactersParity', () => {
    it('pickerTables', 0, () => {
      expect(PICKER_SHAPES.length).assertEqual(20);
      expect(PICKER_SHAPES[0]).assertEqual('whale');
      expect(PICKER_SHAPES[19]).assertEqual('plus');
      expect(PICKER_COLUMNS).assertEqual(5);
      expect(FALLBACK_SHAPE).assertEqual('gumdrop');
    });

    it('rosterDerivation', 0, () => {
      for (let i = 0; i < ROSTER_ROWS.length; i += 1) {
        const row = ROSTER_ROWS[i];
        expect(defaultShape(row.id)).assertEqual(row.shape);
        expect(defaultColor(row.id)).assertEqual(row.color);
        expect(fnv1a(row.id)).assertEqual(row.hash);
        expect(hasShape(row.id)).assertEqual(true);
      }
    });

    it('shapeAliases', 0, () => {
      // `SHAPE_ALIASES`：老名字归一到现行形状。
      expect(resolveShape('zed')).assertEqual('bear');
      expect(resolveShape('wave')).assertEqual('octopus');
      expect(resolveShape('cushion')).assertEqual('squircle');
      expect(resolveShape('dolphin')).assertEqual('whale');
      expect(hasShape('turtle')).assertEqual(true);
      // 不认识的：原样返回，兜底形状是 `gumdrop`。
      expect(resolveShape('nope')).assertEqual('nope');
      expect(hasShape('nope')).assertEqual(false);
      expect(shapeId('nope')).assertEqual('gumdrop');
      expect(shapeId('')).assertEqual('gumdrop');
    });

    it('inkPairs', 0, () => {
      for (let i = 0; i < INK_ROWS.length; i += 1) {
        const row = INK_ROWS[i];
        expect(inkOf(row.name, false)).assertEqual(row.light);
        expect(inkOf(row.name, true)).assertEqual(row.dark);
      }
    });

    it('inkFallbacks', 0, () => {
      // 自定义 hex 原样使用（RN `inkColor` 的 `#rrggbb` 分支）。
      expect(inkOf('#AbCdEf', false)).assertEqual('#AbCdEf');
      // 未知名字 → gray（RN `inkColor` 的 fallback）。
      expect(inkOf('nope', false)).assertEqual('#8A8F98');
      expect(inkOf('nope', true)).assertEqual('#6E737B');
      // 改名前的墨色 id：鸿蒙侧认老名字（`inks.js` 的 `inkName` 口径）。
      // 偏离：RN `inkColor('kimi')` 会落到 gray；这里给 charcoal，
      // 与桌面端同一口径（老 Bot 不掉色）。
      expect(inkOf('kimi', false)).assertEqual('#141416');
      expect(inkOf('mimo', false)).assertEqual('#FF6900');
    });

    it('colorGuards', 0, () => {
      expect(isGradientColor('aurora')).assertEqual(true);
      expect(isGradientColor('red')).assertEqual(false);
      expect(isHexColor('#ff0000')).assertEqual(true);
      expect(isHexColor('#FF00001')).assertEqual(false);
      expect(isHexColor('red')).assertEqual(false);
    });

    it('lookPrecedence', 0, () => {
      // 存了合法值就用存的；非法/空才回落到 id 派生。
      expect(lookShape('whale', 'star')).assertEqual('star');
      expect(lookShape('whale', 'dolphin')).assertEqual('whale');
      expect(lookShape('whale', '')).assertEqual('cloud');
      expect(lookShape('', '')).assertEqual('gumdrop');
      expect(lookColor('whale', 'blue')).assertEqual('blue');
      expect(lookColor('whale', '#123456')).assertEqual('#123456');
      expect(lookColor('whale', 'nope')).assertEqual('red');
      expect(lookColor('', '')).assertEqual('black');
    });
  });

  describe('DeepLinkParity', () => {
    it('parseOpenChatUrl', 0, () => {
      for (let i = 0; i < LINK_CASES.length; i += 1) {
        const testCase = LINK_CASES[i];
        const link: OpenChatLink | undefined = parseOpenChatUrl(testCase.uri);
        if (testCase.kind.length === 0) {
          expect(link === undefined).assertEqual(true);
          continue;
        }
        expect(link !== undefined).assertEqual(true);
        const parsed = link as OpenChatLink;
        expect(parsed.kind).assertEqual(testCase.kind);
        expect(parsed.id).assertEqual(testCase.id);
        expect(parsed.hostId).assertEqual(testCase.host);
      }
    });

    it('schemeGates', 0, () => {
      expect(isPairLink('dsbot://pair?v=1')).assertEqual(true);
      expect(isOpenLink('dsbot://open?kind=needs')).assertEqual(true);
      // RN 用 `startsWith` 且大小写敏感。
      expect(isOpenLink('DSBOT://open?kind=needs')).assertEqual(false);
      expect(isPairLink('dsbot://open?kind=needs')).assertEqual(false);
      expect(isOpenLink('dsbot://pair?v=1')).assertEqual(false);
    });

    it('pairOfferKeepsWholeUri', 0, () => {
      // RN `App.tsx:136-138` 是 `setOffer(url)`：配对页要拿到整条 uri 才能解出
      // `server` / `host` / `key` / `code`，只给 `code=` 会直接 `NOT_DSBOT_PAIR`。
      const uri = 'dsbot://pair?v=1&server=wss%3A%2F%2Frelay.test&host=h1&key=k1&code=c1';
      expect(pairOfferOf(uri)).assertEqual(uri);
    });

    it('queryParamDecodes', 0, () => {
      expect(queryParam('dsbot://open?a=1&b=2', 'b')).assertEqual('2');
      expect(queryParam('dsbot://open?a=%E4%B8%AD', 'a')).assertEqual('中');
      expect(queryParam('dsbot://open?a=x+y', 'a')).assertEqual('x y');
      expect(queryParam('dsbot://open?a', 'a')).assertEqual('');
      expect(queryParam('dsbot://open', 'a')).assertEqual('');
      expect(queryParam('dsbot://open?a=1', 'c')).assertEqual('');
    });
  });

  describe('EnterKeyParity', () => {
    it('enterModeNormalizes', 0, () => {
      expect(enterMode(ENTER_FOLLOW)).assertEqual(ENTER_FOLLOW);
      expect(enterMode(ENTER_SEND)).assertEqual(ENTER_SEND);
      expect(enterMode(ENTER_NEWLINE)).assertEqual(ENTER_NEWLINE);
      // 非三态值（旧布尔、垃圾串、空串）一律落到移动端缺省 `newline`。
      expect(enterMode('')).assertEqual(ENTER_NEWLINE);
      expect(enterMode('bogus')).assertEqual(ENTER_NEWLINE);
    });

    it('sendsOnEnterMatrix', 0, () => {
      // 实测 RN：send 恒真、newline 恒假，两者都不看电脑端。
      expect(sendsOnEnter(ENTER_SEND, true)).assertEqual(true);
      expect(sendsOnEnter(ENTER_SEND, false)).assertEqual(true);
      expect(sendsOnEnter(ENTER_NEWLINE, true)).assertEqual(false);
      expect(sendsOnEnter(ENTER_NEWLINE, false)).assertEqual(false);
      // follow 跟随电脑端。
      expect(sendsOnEnter(ENTER_FOLLOW, true)).assertEqual(true);
      expect(sendsOnEnter(ENTER_FOLLOW, false)).assertEqual(false);
      // 非法 mode 落到 follow 分支（RN 的 if/if/return 结构同样如此）。
      expect(sendsOnEnter('bogus', false)).assertEqual(false);
    });
  });

  describe('LongFileParity', () => {
    it('stripLongNote', 0, () => {
      expect(stripLongNote('[A long message: 42 characters. Open the full text from the file.]\n第一段'))
        .assertEqual('第一段');
      // 缩进必须原样保留（RN `ui-contract.test.ts:71` 同条用例）。
      expect(stripLongNote('[A long message: 3 characters. x]\n    const x = 1'))
        .assertEqual('    const x = 1');
      // 没有标记就一个字都别动。
      expect(stripLongNote('第一段\n第二段')).assertEqual('第一段\n第二段');
      // 标记必须带换行才算（行中间出现不算）。
      expect(stripLongNote('[A long message: 1 characters. x] 尾巴')).assertEqual('[A long message: 1 characters. x] 尾巴');
    });

    it('wholeFileOf', 0, () => {
      const item = new ChatItem();
      expect(wholeFileOf(item) === undefined).assertEqual(true);

      // 只有 `seq` 的 file 不算（RN 要求 `attachmentId`）。
      item.file = fileRef('a.txt', '', 3);
      expect(wholeFileOf(item) === undefined).assertEqual(true);

      // `whole.file` 优先于没有 attachmentId 的 `item.file`。
      item.wholeFile = fileRef('b.txt', 'att-2', undefined);
      expect((wholeFileOf(item) as ChatFileRef).name).assertEqual('b.txt');

      // `item.file` 带 attachmentId 时排在最前。
      item.file = fileRef('c.txt', 'att-1', undefined);
      expect((wholeFileOf(item) as ChatFileRef).name).assertEqual('c.txt');
    });

    it('fileTargetOf', 0, () => {
      const byId = fileTargetOf(fileRef('a.png', 'att-9', 7), 'sess-1');
      expect(byId.attachmentId).assertEqual('att-9');
      expect(byId.sessionId).assertEqual('sess-1');
      expect(byId.seq === undefined).assertEqual(true);

      // 老 host：只有 seq/index，走 session 内序号定位。
      const legacy = fileTargetOf(fileRef('b.png', '', 4), 'sess-2');
      expect(legacy.attachmentId === undefined).assertEqual(true);
      expect(legacy.seq).assertEqual(4);
      expect(legacy.sessionId).assertEqual('sess-2');

      // 附件自己带 sessionId 时优先。
      const own = fileRef('c.png', 'att-3', undefined);
      own.sessionId = 'sess-own';
      expect(fileTargetOf(own, 'sess-3').sessionId).assertEqual('sess-own');
    });
  });

  describe('MarkdownParity', () => {
    it('blocks', 0, () => {
      const blocks: MdBlock[] = tokenizeBlocks(
        '## 标题\n\n```ts\nconst a = 1\n```\n\n> 引用一\n> 引用二\n\n---\n\n![图](a.png)');
      expect(blocks.length).assertEqual(5);
      expect(blocks[0].type).assertEqual('heading');
      expect(blocks[0].level).assertEqual(2);
      expect(blocks[0].text).assertEqual('标题');
      expect(blocks[1].type).assertEqual('code');
      expect(blocks[1].lang).assertEqual('ts');
      expect(blocks[1].text).assertEqual('const a = 1');
      // 引用行折叠成一行（RN 是多段 `<blockquote>`，这里一段一句，视觉同）。
      expect(blocks[2].type).assertEqual('quote');
      expect(blocks[2].text).assertEqual('引用一 引用二');
      expect(blocks[3].type).assertEqual('hr');
      expect(blocks[4].type).assertEqual('image');
      expect(blocks[4].href).assertEqual('a.png');
      expect(blocks[4].alt).assertEqual('图');
    });

    it('lists', 0, () => {
      const blocks: MdBlock[] = tokenizeBlocks('- 一级\n  - 二级\n    - 三级\n- 回到一级');
      expect(blocks.length).assertEqual(4);
      // RN `listItemInfo`：`•` / `◦` / `▪` 按层级换符号。
      expect(blocks[0].marker).assertEqual('•');
      expect(blocks[0].depth).assertEqual(0);
      expect(blocks[1].marker).assertEqual('◦');
      expect(blocks[1].depth).assertEqual(1);
      expect(blocks[2].marker).assertEqual('▪');
      expect(blocks[2].depth).assertEqual(2);
      expect(blocks[3].marker).assertEqual('•');
      expect(blocks[3].depth).assertEqual(0);
      expect(blocks[0].text).assertEqual('一级');
    });

    it('orderedRenumber', 0, () => {
      // RN 用「起点 + 序号」重排，作者写的 `1. 1. 1.` 会显示成 `1. 2. 3.`。
      const blocks: MdBlock[] = tokenizeBlocks('1. 甲\n1. 乙\n1. 丙');
      expect(blocks[0].marker).assertEqual('1.');
      expect(blocks[1].marker).assertEqual('2.');
      expect(blocks[2].marker).assertEqual('3.');
      // 从 3 起就接着 3 往下数。
      const from3: MdBlock[] = tokenizeBlocks('3. 甲\n1. 乙');
      expect(from3[0].marker).assertEqual('3.');
      expect(from3[1].marker).assertEqual('4.');
    });

    it('taskList', 0, () => {
      const blocks: MdBlock[] = tokenizeBlocks('- [ ] 未做\n- [x] 已做\n- [X] 也算已做');
      expect(blocks[0].isTask).assertEqual(true);
      expect(blocks[0].checked).assertEqual(false);
      expect(blocks[0].marker).assertEqual('☐');
      expect(blocks[0].text).assertEqual('未做');
      expect(blocks[1].isTask).assertEqual(true);
      expect(blocks[1].checked).assertEqual(true);
      expect(blocks[1].marker).assertEqual('☑');
      expect(blocks[2].checked).assertEqual(true);
    });

    it('table', 0, () => {
      const blocks: MdBlock[] = tokenizeBlocks('| A | B |\n| --- | ---: |\n| 1 | 2 |\n| 3 |');
      expect(blocks.length).assertEqual(1);
      const table = blocks[0];
      expect(table.type).assertEqual('table');
      expect(table.cols).assertEqual(2);
      expect(table.header[0]).assertEqual('A');
      expect(table.header[1]).assertEqual('B');
      // 每行按列补齐（缺的补空串），内部用 CELL_SEP 连接。
      expect(table.rows.length).assertEqual(2);
      const first: string[] = table.rows[0].split(CELL_SEP);
      expect(first.length).assertEqual(2);
      expect(first[0]).assertEqual('1');
      expect(first[1]).assertEqual('2');
      const second: string[] = table.rows[1].split(CELL_SEP);
      expect(second[0]).assertEqual('3');
      expect(second[1]).assertEqual('');
    });

    it('softBreaksFold', 0, () => {
      // 段落里的软换行按一个空格折叠（RN `normalizeSoftBreaks`）。
      const blocks: MdBlock[] = tokenizeBlocks('第一行\n第二行\n\n另起一段');
      expect(blocks.length).assertEqual(2);
      expect(blocks[0].text).assertEqual('第一行 第二行');
      expect(blocks[1].text).assertEqual('另起一段');
    });

    it('inline', 0, () => {
      const segs: InlineSeg[] = tokenizeInline('**粗** *斜* ***粗斜*** ~~删~~ `码` [链](https://a.test)');
      let bold = 0;
      let italic = 0;
      let strike = 0;
      let code = 0;
      let link = '';
      for (let i = 0; i < segs.length; i += 1) {
        const seg = segs[i];
        if (seg.bold && seg.italic) {
          expect(seg.text).assertEqual('粗斜');
        } else if (seg.bold) {
          bold += 1;
          expect(seg.text).assertEqual('粗');
        } else if (seg.italic) {
          italic += 1;
          expect(seg.text).assertEqual('斜');
        } else if (seg.strike) {
          strike += 1;
          expect(seg.text).assertEqual('删');
        } else if (seg.code) {
          code += 1;
          expect(seg.text).assertEqual('码');
        }
        if (seg.link.length > 0) {
          link = seg.link;
          expect(seg.text).assertEqual('链');
        }
      }
      expect(bold).assertEqual(1);
      expect(italic).assertEqual(1);
      expect(strike).assertEqual(1);
      expect(code).assertEqual(1);
      expect(link).assertEqual('https://a.test');
    });

    it('inlineEdgeCases', 0, () => {
      // 奇数个星号：找不到配对就当普通字符（不要吞字）。
      const odd: InlineSeg[] = tokenizeInline('2 * 3 = 6');
      expect(odd.length).assertEqual(1);
      expect(odd[0].text).assertEqual('2 * 3 = 6');
      // 空文本也必须回一段，视图层才好统一处理。
      const empty: InlineSeg[] = tokenizeInline('');
      expect(empty.length).assertEqual(1);
      expect(empty[0].text).assertEqual('');
      // 只有 ** 里的中文，不该带上星号。
      const onlyBold: InlineSeg[] = tokenizeInline('**只有粗体**');
      expect(onlyBold.length).assertEqual(1);
      expect(onlyBold[0].text).assertEqual('只有粗体');
      expect(onlyBold[0].bold).assertEqual(true);
    });
  });

  describe('DocxParity', () => {
    it('isDocxName', 0, () => {
      expect(isDocxName('报告.docx')).assertEqual(true);
      expect(isDocxName('REPORT.DOCX')).assertEqual(true);
      expect(isDocxName('a.doc')).assertEqual(false);
      expect(isDocxName('a.md')).assertEqual(false);
    });

    it('bodyToMarkdown', 0, () => {
      const markdown = docxBodyToMarkdown(DOCX_XML);
      // 标题按 `w:pStyle` 的 Heading1 映射成 `#`；段落之间一个空行。
      expect(markdown).assertEqual(
        '# 标题一\n\n第一段\n换行后\n\n| 甲 | 乙 |\n| --- | --- |\n| 1 | 2 |');
    });

    it('bodyEdgeCases', 0, () => {
      // 空文档 / 没有 body 标签都不能抛，返回空串交给上层报错。
      expect(docxBodyToMarkdown('')).assertEqual('');
      expect(docxBodyToMarkdown('<x/>')).assertEqual('');
      // 实体与表格里的竖线：`|` 必须转义，否则表格列会错位。
      const escaped = docxBodyToMarkdown(
        '<w:document xmlns:w="x"><w:body><w:p><w:r><w:t>a|b &amp; c</w:t></w:r></w:p>' +
        '<w:tbl><w:tr><w:tc><w:p><w:r><w:t>x|y</w:t></w:r></w:p></w:tc></w:tr></w:tbl></w:body></w:document>');
      expect(escaped).assertEqual('a|b & c\n\n| x\\|y |\n| --- |');
    });

    it('unzipReadsDocumentXml', 0, async () => {
      // 真机管线：造一份 zip → `zlib.decompressFile` 解到缓存 → 读出正文。
      const context = abilityDelegatorRegistry.getAbilityDelegator().getAppContext() as common.Context;
      const root = context.filesDir + '/docx-test-' + Date.now().toString();
      const srcDir = root + '/src/word';
      const docxPath = root + '/sample.docx';
      fs.mkdirSync(srcDir, true);
      writeText(srcDir + '/document.xml', DOCX_XML);
      const options: zlib.Options = { level: zlib.CompressLevel.COMPRESS_LEVEL_DEFAULT_COMPRESSION };
      // `compressFile` 会自己补 `.zip`，所以先压成 zip 再改名成 `.docx`
      // —— 生产路径拿到的就是电脑端给的 `.docx`，解压不依赖扩展名。
      const zipPath = root + '/sample.zip';
      await zlib.compressFile(root + '/src', zipPath, options);
      expect(fs.listFileSync(root).join(',')).assertEqual('sample.zip,src');
      fs.renameSync(zipPath, docxPath);
      const markdown = await readDocxMarkdown(docxPath, root);
      expect(markdown.indexOf('# 标题一') >= 0).assertEqual(true);
      expect(markdown.indexOf('| 甲 | 乙 |') >= 0).assertEqual(true);
      fs.unlinkSync(docxPath);
    });
  });
}
