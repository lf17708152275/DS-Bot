// 同步代际（T020/T021）—— 纯函数化的上游 `mobile/src/team/link.ts` 判定：
//   - `ask`：读请求带 `since`（forceFull 时 -1）与代际 `gen`；
//   - `apply`：旧代际应答作废；只有「进入 forceFull 之后发出的 -1 全量应答」能
//     把手机带到更低 revision，并作废更早代际；未采用的应答要求重读；
//   - `requireFull` / `rebuild`：写被拒 / 在途断链 → 下次读要全量；
//   - `handshake`：boot 变化或 `hello.revision <= 本地` → 重建；
//   - `detach`：断链时未知 boot 或仍有在途写 → 下次必须全量；
//   - `onRevisionEvent`：同/低 revision 事件 → 重建。
//
// 与上游字段一一对应：`revision` / `forceFull` / `forceFullGen` / `baselineGen` /
// `hostBoot` / `bootUnknown`。TeamStore 持有一份本类实例作为唯一判定源。

export class AskedRead {
  since: number = -1;
  gen: number = 0;
}

export class SyncGeneration {
  revision: number = -1;
  forceFull: boolean = false;
  /** 上游 `forceFullGen.current`。 */
  gen: number = 0;
  /** 上游 `baselineGen.current`。 */
  baselineGen: number = 0;
  hostBoot: string = '';
  bootUnknown: boolean = false;

  reset(): void {
    this.revision = -1;
    this.forceFull = false;
    this.gen += 1;
    this.baselineGen = 0;
    this.hostBoot = '';
    this.bootUnknown = false;
  }

  ask(): AskedRead {
    const asked = new AskedRead();
    asked.since = this.forceFull ? -1 : this.revision;
    asked.gen = this.gen;
    return asked;
  }

  requireFull(): void {
    this.forceFull = true;
    this.gen += 1;
  }

  rebuild(): void {
    this.requireFull();
    this.baselineGen = this.gen;
  }

  /**
   * 上游 `apply`：返回是否采用了这份应答；未采用时调用方应重新 poll。
   */
  apply(nextRevision: number, unchanged: boolean, askedGen: number, askedSince: number): boolean {
    if (askedGen < this.baselineGen) {
      return false;
    }
    const freshFull = this.forceFull && !unchanged && askedSince === -1 && askedGen === this.gen;
    if (nextRevision < this.revision) {
      if (!freshFull) {
        return false;
      }
      this.gen += 1;
      this.baselineGen = this.gen;
    }
    this.revision = nextRevision;
    if (freshFull) {
      this.forceFull = false;
    }
    return true;
  }

  /**
   * 上游握手判定：返回是否需要重建（重建后调用方应再读一次全量）。
   * `revisionBeforeHello` 是发出首个读之前手机的 revision。
   */
  handshake(boot: string, helloRevision: number, revisionBeforeHello: number): boolean {
    const restarted = this.hostBoot.length === 0 ? this.bootUnknown : this.hostBoot !== boot;
    const rolledBackOrSame = helloRevision >= 0
      && revisionBeforeHello >= 0
      && helloRevision <= revisionBeforeHello;
    this.hostBoot = boot;
    this.bootUnknown = false;
    if (restarted || rolledBackOrSame) {
      this.rebuild();
      return true;
    }
    return false;
  }

  /** 上游 `detach`：断链时记录「boot 未知」与在途写，下次读全量。 */
  detach(hadWrites: boolean): void {
    if (this.hostBoot.length === 0 && this.revision >= 0) {
      this.bootUnknown = true;
    }
    if (hadWrites) {
      this.requireFull();
    }
  }

  /** 上游 `revision` feed 事件：`revision <= 本地` → 重建，返回是否重建。 */
  onRevisionEvent(revision: number): boolean {
    if (revision <= this.revision) {
      this.rebuild();
      return true;
    }
    return false;
  }
}

// ------------------------------------------------------------ 写队列（纯模型）

export class SerialPlan {
  /** 实际开始顺序（到达序的下标）。 */
  startOrder: number[] = [];
  /** 同一 key 的最大并发（上游语义恒为 1）。 */
  maxPerKey: number = 0;
}

/**
 * 上游写队列：同一 `queueKey`（端点/端点:对象）串行，不同 key 可并发；
 * 前一个失败也会释放队列（`finally` 里 release），不会吞掉后续。
 * 这里用「轮次」纯模拟：同一 key 的第 n 个写必须在第 n-1 个开始之后。
 */
export function planSerialWrites(keys: string[]): SerialPlan {
  const plan = new SerialPlan();
  const roundOf: number[] = [];
  const lastRound = new Map<string, number>();
  for (let i = 0; i < keys.length; i += 1) {
    const key = keys[i];
    const prev = lastRound.get(key);
    const round = prev === undefined ? 0 : prev + 1;
    roundOf.push(round);
    lastRound.set(key, round);
  }
  const order: number[] = [];
  for (let i = 0; i < keys.length; i += 1) {
    order.push(i);
  }
  order.sort((a: number, b: number): number => roundOf[a] !== roundOf[b] ? roundOf[a] - roundOf[b] : a - b);
  plan.startOrder = order;
  let max = 0;
  lastRound.forEach((round: number) => {
    if (round + 1 > max) {
      max = round + 1;
    }
  });
  plan.maxPerKey = max;
  return plan;
}
