import {
  AURORA_COLORS,
  AURORA_STOPS,
  CHAR_BOX,
  CharacterDef,
  characterOf,
  inkOf,
  isGradientColor
} from '../common/Characters';

/**
 * 角色图形渲染 —— 对应 RN 的 `FlatMark`（`ui/marks.tsx`）。
 *
 * RN 走 `react-native-svg`，直接吃 `characterMarkup()` 生成的 SVG 字符串；
 * 鸿蒙没有 SvgXml，这里用 Canvas 重画同一份几何：
 *
 * 1. `fill-rule="evenodd"` 填 body（`ring` 这类镂空形状靠它出内圈）；
 * 2. 依次叠加 `paints` 装饰层（如鲸鱼的高光）；
 * 3. 用 `destination-out` 把两只眼睛挖掉 —— 对应 SVG 里 `mask` 的黑色胶囊，
 *    挖出来是**真透明**，所以头像放在任何底色上都对。
 *
 * path 字符串只是 `M/m L/l H/h V/v C/c Q/q Z/z` 这几条命令，自己扫一遍即可，
 * 不需要引入完整 SVG 解析。
 */

function isCommandToken(token: string): boolean {
  if (token.length !== 1) {
    return false;
  }
  const code = token.charCodeAt(0);
  return (code >= 65 && code <= 90) || (code >= 97 && code <= 122);
}

/**
 * 把 `d` 拆成命令字母与数字串。SVG 允许 **省略分隔符**：`1.9-.2` 是两个数
 * （`1.9` 与 `-.2`），`5.1.5` 也是两个数，所以负号与前缀小数点都要能断词。
 */
function tokenize(d: string): string[] {
  const out: string[] = [];
  let cur = '';
  for (let i = 0; i < d.length; i += 1) {
    const ch = d.charAt(i);
    if (isCommandToken(ch)) {
      if (cur.length > 0) {
        out.push(cur);
        cur = '';
      }
      out.push(ch);
    } else if (ch === ' ' || ch === ',' || ch === '\n' || ch === '\t') {
      if (cur.length > 0) {
        out.push(cur);
        cur = '';
      }
    } else if (ch === '-') {
      // 负号永远是数字的开头，不是延续（path 里没有 `1e-5` 这种写法）。
      if (cur.length > 0) {
        out.push(cur);
      }
      cur = '-';
    } else if (ch === '.' && cur.indexOf('.') >= 0) {
      // `5.1.5` = `5.1` + `.5`
      out.push(cur);
      cur = '.';
    } else {
      cur += ch;
    }
  }
  if (cur.length > 0) {
    out.push(cur);
  }
  return out;
}

function num(token: string): number {
  const value = Number.parseFloat(token);
  return Number.isNaN(value) ? 0 : value;
}

/** SVG `d` → Path2D。支持 M/L/H/V/C/Q/Z 的大小写与重复参数。 */
export function buildPath(d: string): Path2D {
  const path = new Path2D();
  const tokens = tokenize(d);
  let index = 0;
  let cmd = '';
  let cx = 0;
  let cy = 0;
  let startX = 0;
  let startY = 0;

  const has = (offset: number): boolean => index + offset < tokens.length && !isCommandToken(tokens[index + offset]);

  while (index < tokens.length) {
    const token = tokens[index];
    if (isCommandToken(token)) {
      cmd = token;
      index += 1;
      if (cmd === 'Z' || cmd === 'z') {
        path.closePath();
        cx = startX;
        cy = startY;
        continue;
      }
      continue;
    }
    if (cmd.length === 0) {
      // 没有起始命令的脏数据，跳过而不是死循环。
      index += 1;
      continue;
    }

    const relative = cmd === cmd.toLowerCase();
    switch (cmd.toUpperCase()) {
      case 'M': {
        if (!has(1)) {
          index += 1;
          break;
        }
        const x = num(tokens[index]) + (relative ? cx : 0);
        const y = num(tokens[index + 1]) + (relative ? cy : 0);
        index += 2;
        path.moveTo(x, y);
        cx = x;
        cy = y;
        startX = x;
        startY = y;
        // M 之后的连续坐标对按 L 处理（SVG 规范）。
        cmd = relative ? 'l' : 'L';
        break;
      }
      case 'L': {
        if (!has(1)) {
          index += 1;
          break;
        }
        const x = num(tokens[index]) + (relative ? cx : 0);
        const y = num(tokens[index + 1]) + (relative ? cy : 0);
        index += 2;
        path.lineTo(x, y);
        cx = x;
        cy = y;
        break;
      }
      case 'H': {
        if (!has(0)) {
          index += 1;
          break;
        }
        const x = num(tokens[index]) + (relative ? cx : 0);
        index += 1;
        path.lineTo(x, cy);
        cx = x;
        break;
      }
      case 'V': {
        if (!has(0)) {
          index += 1;
          break;
        }
        const y = num(tokens[index]) + (relative ? cy : 0);
        index += 1;
        path.lineTo(cx, y);
        cy = y;
        break;
      }
      case 'C': {
        if (!has(5)) {
          index += 1;
          break;
        }
        const x1 = num(tokens[index]) + (relative ? cx : 0);
        const y1 = num(tokens[index + 1]) + (relative ? cy : 0);
        const x2 = num(tokens[index + 2]) + (relative ? cx : 0);
        const y2 = num(tokens[index + 3]) + (relative ? cy : 0);
        const x = num(tokens[index + 4]) + (relative ? cx : 0);
        const y = num(tokens[index + 5]) + (relative ? cy : 0);
        index += 6;
        path.bezierCurveTo(x1, y1, x2, y2, x, y);
        cx = x;
        cy = y;
        break;
      }
      case 'Q': {
        if (!has(3)) {
          index += 1;
          break;
        }
        const x1 = num(tokens[index]) + (relative ? cx : 0);
        const y1 = num(tokens[index + 1]) + (relative ? cy : 0);
        const x = num(tokens[index + 2]) + (relative ? cx : 0);
        const y = num(tokens[index + 3]) + (relative ? cy : 0);
        index += 4;
        path.quadraticCurveTo(x1, y1, x, y);
        cx = x;
        cy = y;
        break;
      }
      default: {
        index += 1;
        break;
      }
    }
  }
  return path;
}

/**
 * 画一只角色。`markSize` 是边长（vp），内部把所有坐标按 `size / 100` 缩放。
 * 必须 `.backgroundColor(Color.Transparent)`，否则挖出来的眼睛会被底色填平。
 */
@ComponentV2
export struct CharacterMark {
  @Param shape: string = '';
  @Param color: string = '';
  @Param markSize: number = 40;
  /** 深色模式下墨色取第二档（`INKS[color][1]`）。 */
  @Param dark: boolean = false;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private drawn: boolean = false;

  @Monitor('shape', 'color', 'markSize', 'dark')
  onLookChanged(): void {
    if (this.drawn) {
      this.paint();
    }
  }

  private applyFill(): void {
    if (isGradientColor(this.color)) {
      const gradient: CanvasGradient = this.ctx.createLinearGradient(18, 10, 78, 92);
      for (let i = 0; i < AURORA_STOPS.length; i += 1) {
        gradient.addColorStop(AURORA_STOPS[i], AURORA_COLORS[i]);
      }
      this.ctx.fillStyle = gradient;
    } else {
      this.ctx.fillStyle = inkOf(this.color, this.dark);
    }
  }

  private paint(): void {
    const size = this.markSize;
    if (size <= 0) {
      return;
    }
    const ctx = this.ctx;
    const def: CharacterDef = characterOf(this.shape);

    ctx.clearRect(0, 0, size, size);
    ctx.save();
    ctx.scale(size / CHAR_BOX, size / CHAR_BOX);

    // 1. 剪影（evenodd 让 `ring` 这类带内圈的形状正确镂空）
    this.applyFill();
    ctx.fill(buildPath(def.body), 'evenodd');

    // 2. 装饰层
    for (let i = 0; i < def.paintPaths.length; i += 1) {
      ctx.save();
      ctx.globalAlpha = def.paintOps[i];
      ctx.fillStyle = def.paintFills[i];
      ctx.fill(buildPath(def.paintPaths[i]));
      ctx.restore();
    }

    // 3. 眼睛：挖成透明洞（SVG 里是 mask 的黑色胶囊）
    ctx.globalCompositeOperation = 'destination-out';
    for (let i = 0; i + 4 < def.eyes.length; i += 5) {
      const eyeW = def.eyes[i + 2];
      const eyeH = def.eyes[i + 3];
      ctx.save();
      ctx.translate(def.eyes[i], def.eyes[i + 1]);
      ctx.rotate(def.eyes[i + 4] * Math.PI / 180);
      const eye = new Path2D();
      try {
        eye.roundRect(-eyeW / 2, -eyeH / 2, eyeW, eyeH, eyeW / 2);
      } catch (error) {
        // 半径非法时跳过这只眼睛，不影响其余绘制
      }
      ctx.fill(eye);
      ctx.restore();
    }
    ctx.globalCompositeOperation = 'source-over';

    ctx.restore();
    this.drawn = true;
  }

  build() {
    Canvas(this.ctx)
      .width(this.markSize)
      .height(this.markSize)
      .backgroundColor(Color.Transparent)
      .onReady(() => {
        this.paint();
      })
  }
}
