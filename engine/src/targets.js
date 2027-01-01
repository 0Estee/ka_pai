/**
 * 目标选择器的解析：selector → 目标引用数组（需要玩家选择时会 yield）。
 *
 * 从 effects.js 拆出（纯搬移，行为不变）：
 *   describeTarget / resolveTargets（另含内部工具 requireLane）
 *
 * 依赖方向：mechanics/auras/keywords ← targets ← actions
 */

import { LANES, ADJACENT_LANES, LANE_NAME, SIDE_NAME } from './constants.js';
import { matchesTargetFilter, isFrozen } from './keywords.js';
import { filterCtx } from './auras.js';
import { laneUnits, allUnitsInLane, allUnits, findControlSpot } from './mechanics.js';
import { asUnit, asKing } from './amounts.js';
import { nextInt } from './rng.js';

/** 目标引用的可读名（用于日志与提示） */
export function describeTarget(t) {
  if (!t) return '无';
  if (t.kind === 'king') return `${SIDE_NAME[t.side]}国王`;
  return `${t.unit.name}#${t.unit.uid}`;
}

/**
 * 这次选择要不要**真的问真人**（而不是被自动代答）。
 *
 * 触发器（异能）在**自动阶段**发作时 `state.autoResolveChoices` 是 true，
 * 引擎的默认口径是「取第一个选项」—— 真人永远看不到面板。可有些牌的
 * 目标本来就必须由它主人自己挑（卡牌「狙击手」的『开战时:造成2点伤害』）：
 * 卡片在 selector 上写 `askHuman: true` 来表达这层意思，于是判据是
 * 「**这次效果的主人是哪一方**」：
 *   主人是真人（`state.humanSide`，没声明时默认 0）→ 请求带 `noAuto`
 *     → choices.js 的 takeChoice 挂起等人（界面渲染选项，玩家点完喂回来）
 *   主人是 AI → 不带 `noAuto`，照旧在自动阶段算一个（取第一个选项）
 *
 * ⚠️ 判据是 `humanSide` 而不是 `autoResolveChoices` —— 与
 *   engine/src/combat.js 的 pickCombatTarget 同一条教训：后者是「调用方当下
 *   把开关开成什么」，回放/锁步时那个开关与原局不一致，同一问就会有
 *   「原局挂起、回放自动答」的分叉；「这一方是不是真人」则两边永远一样。
 */
function askHumanFor(state, ctx, selector) {
  if (!selector || selector.askHuman !== true) return false;
  const human = state.humanSide === undefined ? 0 : state.humanSide;
  return ctx.controller === human;
}

/**
 * AI 自己挑「一个敌方目标」时的口径（作者 2026-10-05：「ai补刀脆的」）。
 *
 * 有单位可选就挑**当前生命最低**的那个（同血取 uid 最小的，和
 * lowestHpEnemyUnit 用同一条 tie-break，结果确定、不依赖遍历顺序）；
 * 一个单位都没有时才去打国王  那种情况下选项里本来也只剩国王。
 *
 * 挂在选择器的 choose 上（而不是改 takeChoice 的默认「取第一个选项」）：
 * 只有「选敌方」这几类需要这层判断，选自己人的口径不动。
 * 真人那一侧不受影响：askHuman 的请求会带 noAuto，在 choose 之前就挂起等人。
 */
export function pickFragileTarget(state, options) {
  const units = allUnits(state);
  let best = null;
  for (const o of options) {
    if (!o || o.king) continue;
    const u = units.find((x) => x.uid === o.uid);
    if (!u) continue;
    if (!best || u.hp < best.hp || (u.hp === best.hp && u.uid < best.uid)) best = u;
  }
  if (best) return { uid: best.uid };
  const king = options.find((o) => o && o.king);
  if (king) return { king: true, side: king.side };
  return options[0] || null;
}

/**
 * 解析目标选择器，返回目标引用数组。
 * 需要玩家选择时会 yield。
 *
 * ctx 中可用：source / controller / chosenLane / chosenTargetUid
 */
function* resolveTargetsInner(state, ctx, selector) {
  if (!selector) return [];
  const { controller: me, source } = ctx;
  const foe = 1 - me;

  /**
   * 批量选择器统一走这里：**过滤器必须生效**。
   *
   * 早期版本让 allEnemyUnits / allOwnUnits 直接返回全部单位、**完全忽略 filter**，
   * 于是「平地上的所有敌人获得-1⚔-1♥」（酸雨）这类卡写不出正确效果 ——
   * 而且不会报错，只会安静地把整场都打一遍。现在统统过 matchesTargetFilter。
   */
  const batch = (list) => {
    /**
     * ⚠一律过 matchesTargetFilter，**不能只在写了 filter 时才过**：
     * 「无法选中」本身就是过滤器的一部分（见 keywords.js），
     * 没有 filter 的批量选择器（如「所有敌方单位」）也必须把它排除掉，
     * 否则范围伤害照样能打到它 —— 而作者的口径是「不可被影响」。
     */
    const filtered = list.filter((u) => matchesTargetFilter(u, selector.filter, filterCtx(state, source)));
    return filtered.map(asUnit);
  };

  // ── 不需要选择的选择器
  switch (selector.kind) {
    case 'self':
      return asUnit(source) ? [asUnit(source)] : [];

    case 'ownKing':
      return [asKing(me)];

    case 'enemyKing':
      return [asKing(foe)];

    case 'allOwnUnits':
      return batch(allUnits(state).filter((u) => u.side === me));

    case 'allEnemyUnits':
      return batch(allUnits(state).filter((u) => u.side === foe));

    /** 场上**双方**所有单位（卡牌「灭世：消灭场上所有单位」） */
    case 'allUnits':
      return batch(allUnits(state));

    /**
     * 「有敌人受到伤害时，对其造成X点伤害」里的那个「其」。
     * 目标来自触发事件的 payload，不需要玩家选择。
     */
    case 'triggerVictim': {
      const victim = ctx.payload && ctx.payload.victim;
      return victim && !victim.removed ? [asUnit(victim)] : [];
    }

    case 'allEnemyUnitsInLane': {
      const lane = ctx.chosenLane;
      if (!lane) yield* requireLane(ctx, selector);
      return batch(laneUnits(state, ctx.chosenLane, foe));
    }

    case 'adjacentEnemyUnits': {
      /**
       * 相邻线路的敌方单位。
       *
       * `includeSelf: true` 时**连自己这一路也算**（卡牌「沧龙」：回合开始消灭
       * 自己线上和相邻线上的所有敌人 —— 作者 2026-10-25）。自己这一路排最前面。
       */
      const lane = ctx.chosenLane;
      if (!lane) yield* requireLane(ctx, selector);
      const out = [];
      if (selector.includeSelf) out.push(...laneUnits(state, ctx.chosenLane, foe));
      for (const adj of ADJACENT_LANES[ctx.chosenLane]) out.push(...laneUnits(state, adj, foe));
      return batch(out);
    }

    /**
     * 来源所在线路上的**双方**所有单位。
     * 卡面「自己线上的所有单位」用的是「单位」不是「敌人」
     * （导弹、青蛙），所以不能用只含敌方的 allEnemyUnitsInLane 顶替。
     */
    case 'allUnitsInLane': {
      const lane = ctx.chosenLane;
      if (!lane) yield* requireLane(ctx, selector);
      return batch(allUnitsInLane(state, ctx.chosenLane));
    }

    case 'allLanesEnemyUnitsInLane': {
      // 用于「溅射」：所有线路上的敌方单位
      const out = [];
      for (const lane of LANES) out.push(...laneUnits(state, lane, foe));
      return batch(out);
    }

    /**
     * 随机 N 名敌方单位（精通技能「奥义」，作者 2026-10-24）。
     * 用 state.rng 抽，结果确定 —— 回放 / 联机锁步两边抽到同一批人。
     * 不足 N 个就全给（不会重复）。
     */
    case 'randomEnemyUnits': {
      let pool = allUnits(state).filter((u) => u.side === foe);
      pool = pool.filter((u) => matchesTargetFilter(u, selector.filter, filterCtx(state, source)));
      const n = Math.max(1, Number(selector.count) || 1);
      const picked = [];
      while (picked.length < n && pool.length > 0) {
        const idx = nextInt(state.rng, pool.length);
        picked.push(pool[idx]);
        pool.splice(idx, 1);
      }
      return batch(picked);
    }

    /**
     * 生命最低的敌方单位（卡牌「鲸鲨：打出:消灭一名♥最低的敌人」）。
     *
     * 平手时**不再替玩家拍板**（作者 2026-11-01）：「如果有多个生命值相等且
     * 最小的单位，应该能够选择」。并列的那几个原样列出来问一次；只有一个候选
     * 就直接用，不多弹一次面板。
     * （旧口径是平手取 uid 最小的那个，玩家没有发言权 —— 鲸鲨 / 暴食都吃过这个。）
     */
    case 'lowestHpEnemyUnit': {
      let pool = allUnits(state).filter((u) => u.side === foe);
      pool = pool.filter((u) => matchesTargetFilter(u, selector.filter, filterCtx(state, source)));
      if (pool.length === 0) return [];
      const min = Math.min(...pool.map((u) => u.hp));
      const ties = pool.filter((u) => u.hp === min).sort((a, b) => a.uid - b.uid);
      return yield* chooseAmongTies(state, ctx, selector, ties, '♥最低');
    }

    /**
     * 复用**同一个**已选定的目标（actions.js 的 compound op 专用；卡牌「二式剑心」：
     * 一名队友攻击力设为4 + 额外攻击一次，两件事打的是同一个人）。
     *
     * 与 chosenEnemyUnit 等选择器的区别：这里**永远不发起新的交互**，
     * 目标由父动作选好之后写进子动作的 ctx（chosenTargetUid / chosenTargetIsKing）。
     * 拿不到目标就返回空数组，子动作自然整段跳过。
     */
    case 'compoundTarget': {
      if (selector.unitOnly && ctx.chosenTargetIsKing) return [];
      if (ctx.chosenTargetIsKing) {
        return ctx.chosenTargetKingSide === undefined ? [] : [asKing(ctx.chosenTargetKingSide)];
      }
      if (ctx.chosenTargetUid == null) return [];
      const picked = allUnits(state).find((u) => u.uid === ctx.chosenTargetUid);
      return picked && !picked.removed && matchesTargetFilter(picked, selector.filter, filterCtx(state, source)) ? [asUnit(picked)] : [];
    }

    case 'chosenEnemyUnit':
    case 'chosenOwnUnit':
    // 卡面写「一个单位」没说敌我（第3补给营）
    case 'chosenAnyUnit':
    case 'chosenEnemyFront': {
      const anySide = selector.kind === 'chosenAnyUnit';
      const wantSide = selector.kind === 'chosenOwnUnit' ? me : foe;
      // 「选敌方单位」的选择交给 AI 时按「补刀脆的」挑（作者 2026-10-05）
      const wantEnemy = selector.kind !== 'chosenOwnUnit' && selector.kind !== 'chosenAnyUnit';

      // 调用方已直接指定目标（UI 点选 / AI 决策）——优先使用，不再发起交互。
      // 即便调用方直接指定，也要过一遍过滤器，保证引擎是最终权威：
      // 界面/AI 的 bug 不会让非法目标生效。
      if (ctx.chosenTargetUid != null) {
        const picked = allUnits(state).find((u) => u.uid === ctx.chosenTargetUid);
        if (!picked || (!anySide && picked.side !== wantSide)) return [];
        if (!matchesTargetFilter(picked, selector.filter, filterCtx(state, source))) return [];
        // 「另一个单位」（人性の爱第二问）：重复选同一个不算数
        if (selector.excludeUid != null && picked.uid === selector.excludeUid) return [];
        // 「控制」：控制者那一侧没地方落脚，这次控制根本做不成
        if (selector.controlRoom && !findControlSpot(state, picked, me)) return [];
        return [asUnit(picked)];
      }

      let options = anySide ? allUnits(state) : allUnits(state).filter((u) => u.side === wantSide);
      if (selector.kind === 'chosenEnemyFront' && ctx.chosenLane) {
        options = options.filter((u) => u.lane === ctx.chosenLane && u.row === 'front');
      }
      // 统一走 matchesTargetFilter（支持 maxAtk / row / keyword 等条件，
      // 例如「滚石：消灭一名攻击力≤2的敌人」）
      if (selector.filter) {
        options = options.filter((u) => matchesTargetFilter(u, selector.filter, filterCtx(state, source)));
      }
      // 献祭类效果不把「效果来源自己」列进候选（选了也只会被 op 过滤掉，白点一次）
      if (selector.excludeSource && ctx.source) options = options.filter((u) => u !== ctx.source);
      /**
       * 「另一个单位」（心驭「人性の爱」第二问）：把已经选中的那个排除掉。
       * 只在选择器上声明 —— 不写进 filter，是因为 filter 是「这张牌能不能打它」的口径，
       * 而这里排除的是「这一问里刚刚点过的那一个」，跟卡牌强度无关。
       */
      if (selector.excludeUid != null) options = options.filter((u) => u.uid !== selector.excludeUid);
      /**
       * 「控制」类效果（心驭）：控制者那一侧**得有地方落脚**，
       * 否则玩家点了也会白打一张牌。判据与 board.js 的 controlUnit 同一个函数，
       * 所以「界面上能点 = 引擎一定放得下」。
       */
      if (selector.controlRoom) options = options.filter((u) => !!findControlSpot(state, u, me));
      if (options.length === 0) return [];

      const answer = yield {
        type: 'chooseUnit',
        side: me,
        prompt: selector.prompt || (anySide ? '选择一个单位' : `选择一个${SIDE_NAME[wantSide]}单位`),
        options: options.map((u) => ({ uid: u.uid, label: `${u.name} (${u.atk}/${u.hp}) ${LANE_NAME[u.lane]}-${u.row}` })),
        choose: wantEnemy ? () => pickFragileTarget(state, options) : undefined,
        noAuto: askHumanFor(state, ctx, selector) || undefined,
      };
      const picked = options.find((u) => u.uid === answer.uid);
      return picked ? [asUnit(picked)] : [];
    }

    /**
     * 敌方单位**或敌方国王** —— 用于卡面只写「造成X点伤害」而不限定目标的牌。
     *
     * 作者裁决：这类牌可以选择国王作为目标（推翻了原先「攻击性锦囊不能指定国王」的假设）。
     * selector.allowKing === false 可以关掉打国王，只留单位。
     * selector.filter 只作用于单位，对国王无效（国王不是单位，没有攻击力/词条）。
     */
    case 'chosenEnemyTarget': {
      const allowKing = selector.allowKing !== false;

      // 调用方已直接指定目标（UI 点选 / AI 决策）——优先使用，不再发起交互。
      // allowKing:false 的卡牌即使被错误地指定了国王，也必须无效。
      if (ctx.chosenTargetIsKing) {
        return allowKing ? [asKing(foe)] : [];
      }
      if (ctx.chosenTargetUid != null) {
        const picked = allUnits(state).find((u) => u.uid === ctx.chosenTargetUid);
        if (!picked || picked.side !== foe) return [];
        if (!matchesTargetFilter(picked, selector.filter, filterCtx(state, source))) return [];
        return [asUnit(picked)];
      }

      const options = [];
      for (const u of allUnits(state)) {
        if (u.side !== foe) continue;
        if (!matchesTargetFilter(u, selector.filter, filterCtx(state, source))) continue;
        options.push({
          uid: u.uid,
          label: `${u.name} (${u.atk}/${u.hp}) ${LANE_NAME[u.lane]}-${u.row === 'front' ? '前排' : '后排'}`,
        });
      }
      if (allowKing) {
        options.push({
          king: true,
          side: foe,
          label: `${SIDE_NAME[foe]}的国王（♥ ${state.players[foe].kingHp}）`,
        });
      }
      if (options.length === 0) return [];

      const answer = yield {
        type: 'chooseEnemyTarget',
        side: me,
        prompt: selector.prompt || '选择敌方单位或敌方国王',
        options,
        choose: () => pickFragileTarget(state, options),
        noAuto: askHumanFor(state, ctx, selector) || undefined,
      };
      if (answer && answer.king) return [asKing(answer.side)];
      const picked = allUnits(state).find((u) => u.uid === (answer ? answer.uid : null));
      return picked ? [asUnit(picked)] : [];
    }

    /**
     * 触发事件里被指向的那个单位（键名 unit / played / victim 都认）。
     * 「友方单位打出时:随机使其获得+1攻击力或+1生命」（科学令牌「新兴研究」U421 的国王被动）
     * 用得上：国王的被动没有来源单位，目标只能由触发方塞进 payload。
     */
    case 'payloadUnit': {
      const u = ctx.payload && (ctx.payload.unit || ctx.payload.played || ctx.payload.victim);
      return u && !u.removed ? [asUnit(u)] : [];
    }

    /**
     * 所有被冻结的敌方单位（极寒「冰轮狂舞」「寒星追」）。
     * 冻结是状态标记（keywords.js 的 isFrozen），不是印在卡面上的词条。
     */
    case 'allFrozenEnemyUnits':
      return batch(allUnits(state).filter((u) => u.side === foe && isFrozen(u)));

    /**
     * 攻击力最高的敌方单位（罪恶「妒忌」）。
     * 平手同样交给玩家挑（作者 2026-11-01，与「鲸鲨」同一条口径）——
     * 旧口径是取 uid 最小的那个，等于替玩家选了「打哪个大哥」。
     */
    case 'highestAtkEnemyUnit': {
      let pool = allUnits(state).filter((u) => u.side === foe);
      pool = pool.filter((u) => matchesTargetFilter(u, selector.filter, filterCtx(state, source)));
      if (pool.length === 0) return [];
      const max = Math.max(...pool.map((u) => u.atk));
      const ties = pool.filter((u) => u.atk === max).sort((a, b) => a.uid - b.uid);
      return yield* chooseAmongTies(state, ctx, selector, ties, '⚔最高');
    }

    /**
     * ctx.chosenLanes 里所有敌方单位（极寒「冰刃出击」选中的两条相邻线路）。
     * 线路由前一条 chooseLanes 动作写进 ctx，这里不再单独提问。
     */
    case 'chosenLanesEnemyUnits': {
      const out = [];
      for (const lane of ctx.chosenLanes || []) out.push(...laneUnits(state, lane, foe));
      return batch(out);
    }

    default:
      throw new Error(`未知的目标选择器: ${selector.kind}`);
  }
}

/** 需要一个线路选择时，向驱动器请求 */
function* requireLane(ctx, selector) {
  const answer = yield {
    type: 'chooseLane',
    side: ctx.controller,
    prompt: selector.prompt || '选择一条线路',
    options: LANES.map((l) => ({ lane: l, label: LANE_NAME[l] })),
  };
  ctx.chosenLane = answer.lane;
}

/**
 * 「生命最低 / 攻击最高」这类**唯一极值**选择器在**平手**时的处理。
 *
 * 作者 2026-11-01：鲸鲨「消灭生命值最小的敌人时如果有多个生命值相等且最小的单位，
 * 应该能够选择（现在不行）」。所以并列的那几个不再由引擎挑，而是**问一次**；
 * 只有一个候选就直接用 —— 平手才多弹一次面板。
 *
 * 谁答：
 *   · 真人那一侧 → `noAuto`（请求自身属性，判据是 humanSide，不是全局开关）
 *     → 挂起等人点，回放/锁步照样是录下来的那条答案；
 *   · AI / 没有真人 → 不写 noAuto，由 takeChoice 走 `choose` 或自动代答。
 * 自动代答的口径按 uid 升序（与旧行为一致，结果确定、不依赖遍历顺序）。
 */
function* chooseAmongTies(state, ctx, selector, ties, what) {
  if (ties.length === 0) return [];
  if (ties.length === 1) return [asUnit(ties[0])];
  const options = ties.map((u) => ({
    uid: u.uid,
    label: `${u.name} (${u.atk}/${u.hp}) ${LANE_NAME[u.lane]}-${u.row === 'front' ? '前排' : '后排'}`,
  }));
  const human = state.humanSide === undefined ? 0 : state.humanSide;
  const answer = yield {
    type: 'chooseUnit',
    side: ctx.controller,
    prompt: selector.prompt || `有 ${ties.length} 名${what}的敌人并列，选择一名`,
    options,
    choose: () => ({ uid: ties[0].uid }),
    noAuto: ctx.controller === human || undefined,
  };
  const picked = ties.find((u) => u.uid === (answer ? answer.uid : null));
  return picked ? [asUnit(picked)] : [];
}

/**
 * 对外的目标解析入口：只是把 resolveTargetsInner 的结果抄一份到 ctx.spellTargets 上。
 *
 * 有什么用：音乐阵营超能力「和弦」U416 是**在手牌中**的被动  「有敌方单位成为锦囊牌的
 * 目标时使其-1攻击力-1生命」。锦囊的目标是在这里解析出来的，所以只有这一条公共入口
 * 才能把所有解析路径（点选 / 范围 / 最低血量 / 国王选项）一网打尽。
 * 只在 ctx.spellTargets 存在时记录  那个数组由 play.js 的锦囊结算入口创建，
 * 所以单位异能的解析不会误记成「锦囊的目标」。
 */
export function* resolveTargets(state, ctx, selector) {
  const out = yield* resolveTargetsInner(state, ctx, selector);
  if (ctx && Array.isArray(ctx.spellTargets)) {
    for (const t of out) {
      if (t.kind === 'unit' && t.unit.side !== ctx.controller) ctx.spellTargets.push(t.unit);
    }
  }
  return out;
}

