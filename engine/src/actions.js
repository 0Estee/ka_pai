/**
 * 效果动作的执行：execActions / execAction（效果的 switch 主体）。
 *
 * 从 effects.js 拆出（纯搬移，行为不变）：
 *   execActions / execAction（另含条件求值 evalCondition）
 *
 * 依赖方向：mechanics/auras ← amounts/targets ← actions
 */

import { LANES, ADJACENT_LANES, LANE_NAME, fixNum } from './constants.js';
import { isFrozen, KEYWORD_DEFS, KEYWORDS_NOT_GRANTABLE } from './keywords.js';
import { hasRooted, getKeyword, effectiveAtk } from './auras.js';
import {
  dealDamage, destroyUnit, healUnit, healKing, buffAtk, buffMaxHp, debuffMaxHp,
  drawCards, gainMana, gainManaCap, laneUnits, allUnits, log, freezeUnit,
  canMoveTo, moveUnitToLane, grantKeyword, vanishUnit, bounceUnit, setUnitStats,
  controlUnit, returnControlledUnit,
  sealUnit, returnCardsToDeck, advanceStatStep, addDamageCap, revokeKeyword, transformUnit,
  buffKeywordX, lockAtk, queueTrigger,
} from './mechanics.js';
import { resolveTargets } from './targets.js';
import { resolveAmount, resolveSide } from './amounts.js';
import { queueDelayedSummon, RAW_MATERIAL_IDS, takeRawMaterial, drawFlame, resetFlamePile, checkFlameLotus } from './factions.js';
import { nextInt } from './rng.js';

/**
 * 召唤落点的询问（作者 2026-10-04：召唤时直接在场上选一个位置放下）。
 * 只在这张牌没写死落点、调用方也没指定时才问；合法格只有一个就直接用。
 * 判据与 targets.js 的 askHumanFor 一致：这一方是真人 -> 带 noAuto 挂起等人，
 * AI 那一侧照旧取第一个选项（回放/锁步两边永远走同一条路）。
 */
/**
 * 「每扣除 1♥，便…」（卡牌「红火蚁：每扣除1♥,便对指定单位造成1点伤害」）。
 *
 * 作者 2026-10-25 澄清：**打出时扣的血也要触发**。也就是「数值修改扣掉的生命」
 * 同样算「扣除♥」—— 不只是挨打。
 *
 * ⚠ 播的是 `onHpLost`，不是 `onDamaged`：数值修改不是伤害（裁决 D25），
 *   装甲 / 祝福 / 荆棘 / 「有敌人受到伤害时」的观察者一律不惊动。
 * ⚠ 单位被扣死时不播 —— 它已经走了，走的是「被消灭:」那条路。
 */
function queueHpLost(state, unit, hpBefore) {
  if (!unit || unit.removed || unit.hp >= hpBefore) return;
  const lost = fixNum(hpBefore - unit.hp);
  if (lost <= 0) return;
  queueTrigger(state, unit, 'onHpLost', { amount: lost, hpLoss: true });
}

function* askSummonCell(ctx, side, cardId, prompt) {
  const cells = ctx.api && ctx.api.legalSummonCells ? ctx.api.legalSummonCells(ctx.state, side, cardId) : [];
  if (cells.length === 0) return null;
  if (cells.length === 1) return cells[0];
  const human = ctx.state.humanSide === undefined ? 0 : ctx.state.humanSide;
  const answer = yield {
    type: 'summonCell',
    side,
    prompt: prompt || '选择召唤位置',
    options: cells,
    noAuto: side === human || undefined,
  };
  return answer && answer.lane ? answer : cells[0];
}

/**
 * 「两个单位打一架」（心驭「人性の爱」的「与其战斗」）。
 *
 * 和开战一样**同时结算**：两边的伤害先各自算出来，再依次落地 ——
 * 所以 A 被 B 打死时，A 那一击照样打得出去（同归于尽）。
 * 伤害走 dealDamage（护甲 / 荆棘 / 暴击 / 溅射这些词条照常生效）。
 */
function duelUnits(state, ctx, a, b) {
  const powerOf = (u) => (u.attackWithHp ? Math.max(0, u.hp) : effectiveAtk(state, u));
  const toB = Math.max(0, powerOf(a));
  const toA = Math.max(0, powerOf(b));
  log(state, { type: 'duel', a: a.uid, b: b.uid, toA, toB, cardId: ctx.card ? ctx.card.id : null });
  if (toB > 0 && !b.removed) {
    dealDamage(state, a, { kind: 'unit', unit: b }, toB, { reason: '「' + a.name + '」交战' });
  }
  if (toA > 0 && !a.removed) {
    dealDamage(state, b, { kind: 'unit', unit: a }, toA, { reason: '「' + b.name + '」交战' });
  }
}

/**
 * 执行一组效果动作。
 * ctx: { state, source, controller, card, chosenLane, chosenTargetUid, api }
 */
export function* execActions(state, ctx, actions) {
  // A drop preselects only the first independent target. Compound children share their parent.
  let consumed = false;
  for (const action of actions || []) {
    if (['chosenEnemyUnit', 'chosenOwnUnit', 'chosenAnyUnit', 'chosenEnemyTarget', 'chosenEnemyFront'].includes(action.target?.kind)) {
      if (consumed) ctx = { ...ctx, chosenTargetUid: null, chosenTargetIsKing: false, chosenTargetKingSide: undefined };
      consumed = true;
    }
    yield* execAction(state, ctx, action);
  }
}

/** 执行单个效果动作 */
export function* execAction(state, ctx, action) {
  const me = ctx.controller;
  const foe = 1 - me;

  switch (action.op) {
    /**
     * 「抉择」（卡牌「歼-10：打出:抉择:获-4花费和穿透1；或+4⚔+2♥和装甲1」）。
     * 效果打到一半**反问玩家**，选完再继续 —— 走的是引擎既有的挂起协议
     * （`state.autoResolveChoices = false` 时把 `{request, gen}` 存进 `state.pending`，
     * 界面渲染出来让玩家点，然后 `resolveChoice` 恢复）。
     * AI 侧因为 `autoResolveChoices` 恒为 true，会取第一个选项。
     */
    case 'choose': {
      const all = action.options || [];
      if (!all.length) break;
      /**
       * 选项可以带 `if`：条件不成立就**不出现在选项里**，也不会被执行。
       *
       * 为什么需要：卡面写的是「献祭一名队友:获得…」，这句的**前提**是场上有队友可献。
       * 以前选项是死的，没有队友时玩家照样能选「献祭一名队友」：
       *   · `sacrifice` 动作解析不到目标 → 什么也没献祭（不报错）；
       *   · 但这条分支**后面的效果照常结算** —— 白拿 +1/+1、国王照掉血、
       *     该打的 5 点伤害照打（作者 2026-10 报的
       *     「恶魔阵营在场上没有友军的情况下也可以献祭」）。
       * 与其在每张卡里手写 conditional，不如让选项自己声明前提。
       */
      const options = all.filter((o) => !o.if || evalCondition(state, ctx, o.if));
      if (!options.length) break;
      const answer = yield {
        type: 'chooseOption',
        side: me,
        prompt: action.prompt || '选择一项',
        options: options.map((o, i) => ({ index: i, label: o.label || `选项${i + 1}` })),
      };
      const idx = answer && typeof answer.index === 'number' ? answer.index : 0;
      const picked = options[idx] || options[0];
      yield* execActions(state, ctx, picked.actions || []);
      break;
    }

    // ── 失效 / 状态
    /**
     * 「无法选中」状态（卡牌「神威：令一名队友无法选中一回合」）。
     * 挂一个带到期回合的标记，`matchesTargetFilter` 会拒绝它 —— 什么都不能选它。
     * 到期清理在 engine 的 onTurnEnd（和有时限词条一起）。
     */
    case 'untargetable': {
      const targets = yield* resolveTargets(state, ctx, action.target || { kind: 'chosenOwnUnit' });
      const turns = action.turns === undefined ? 1 : resolveAmount(state, ctx, action.turns);
      for (const t of targets) {
        if (t.kind !== 'unit' || t.unit.removed) continue;
        t.unit.marks.push({ type: 'untargetable', untilTurn: state.turn + turns - 1 });
        log(state, { type: 'untargetable', uid: t.unit.uid, untilTurn: state.turn + turns - 1 });
      }
      break;
    }

    /**
     * 撤掉一个词条。用于「卫兵」——作者裁定「在封印异能之后就可以攻击了」，
     * 所以封印的同时要把它身上的「无法攻击」摘掉。
     */
    case 'revokeKeyword': {
      const targets = yield* resolveTargets(state, ctx, action.target || { kind: 'self' });
      for (const t of targets) {
        if (t.kind !== 'unit' || t.unit.removed) continue;
        revokeKeyword(state, t.unit, action.keyword);
      }
      break;
    }

    /** 「依次变为」（卡牌「劫匪团队」）：每次触发往后走一格身材 */
    case 'cycleStats': {
      const targets = yield* resolveTargets(state, ctx, action.target || { kind: 'self' });
      for (const t of targets) {
        if (t.kind !== 'unit' || t.unit.removed) continue;
        advanceStatStep(state, t.unit, action.steps || []);
      }
      break;
    }

    /**
     * 「本回合，所有敌方卡牌造成的伤害至多为 X」（卡牌「反应装甲」）。
     * side 写的是**被限制的那一方**：'opponent' = 对手打出的伤害被封顶。
     */
    case 'capDamage': {
      const side = resolveSide(action.side === undefined ? 'opponent' : action.side, me);
      addDamageCap(state, side, resolveAmount(state, ctx, action.value), action.turns || 1);
      break;
    }

    /**
     * 条件分支（卡牌「四号坦克H型：若场上敌人数不大于队友数,获双重打击,否则,额外攻击一次」）。
     * `if` 目前支持 `{ compare: 'enemiesLEAllies' }` 与 `{ compare: 'enemiesLTAllies' }`。
     */
    case 'conditional': {
      const ok = evalCondition(state, ctx, action.if);
      yield* execActions(state, ctx, ok ? (action.then || []) : (action.else || []));
      break;
    }

    /**
     * 「偷取对方国王 1 币」（卡牌「盗贼」）。
     * **作者 2026-09 裁决**：改成局内效果 —— 对方**下回合少 1 点费用**。
     * 记在对方身上的 `manaPenalty` 上，由 engine 的回合开始费用重置去结清。
     */
    case 'taxMana': {
      const side = resolveSide(action.side === undefined ? 'opponent' : action.side, me);
      const amount = resolveAmount(state, ctx, action.amount === undefined ? 1 : action.amount);
      state.players[side].manaPenalty = (state.players[side].manaPenalty || 0) + amount;
      log(state, { type: 'mana-tax', side, amount, total: state.players[side].manaPenalty });
      break;
    }

    // ── 造成伤害
    case 'damage': {
      const targets = yield* resolveTargets(state, ctx, action.target);
      for (const t of targets) {
        if (t.kind === 'unit' && t.unit.removed) continue;
        dealDamage(state, ctx.source || null, t, resolveAmount(state, ctx, action.amount, t), {
          ignoreMechanisms: !!action.ignoreMechanisms,
          noKeywords: !!action.noKeywords || !!ctx.noKeywordsForDamage,
          // 「有敌人受到伤害时」的观察者自身造成的伤害不再惊动观察者，防无限连锁
          noWatchers: !!action.noWatchers || !!ctx.noWatchersForDamage,
          // 「受到伤害:」异能自己造成的伤害不再触发「受到伤害:」，防无限递归
          noDamagedTrigger: !!action.noDamagedTrigger || !!ctx.noDamagedTriggerForDamage,
          // 受伤原因（作者 2026-10-22：每次卡牌受伤都写明是谁 / 哪张牌）
          reason: ctx.card && ctx.card.name ? '「' + ctx.card.name + '」' : (action.reason || '效果伤害'),
          // 「受到的来自锦囊的伤害 -1」（精通技能「不屈」）：这次伤害来自锦囊牌
          fromSpell: !!(ctx.card && ctx.card.type === 'spell'),
        });
        // 「视为攻击」（卡牌「橄榄球」：锦囊带「溅射1」）——
        // 锦囊本身不进行攻击，所以溅射要靠这个开关显式打开：
        // 打完主目标之后，按来源（锦囊的虚拟来源）身上的溅射词条溅到相邻线路。
        if (action.asAttack && ctx.source && t.kind === 'unit' && !t.unit.removed) {
          const splash = getKeyword(state, ctx.source, 'splash');
          if (splash && splash.x > 0) {
            // 「敌方单位」是相对**来源**说的，不是相对主目标
            const foeSide = 1 - ctx.source.side;
            for (const adj of ADJACENT_LANES[t.unit.lane]) {
              for (const e of laneUnits(state, adj, foeSide)) {
                if (e.removed) continue;
                dealDamage(state, ctx.source, { kind: 'unit', unit: e }, splash.x, { noCap: true, reason: '溅射（' + ((ctx.card && ctx.card.name) || '效果') + '）' });
              }
            }
          }
        }
      }
      break;
    }

    // ── 消灭
    case 'destroy': {
      const targets = yield* resolveTargets(state, ctx, action.target);
      for (const t of targets) {
        if (t.kind === 'unit') destroyUnit(state, t.unit, action.reason || 'effect');
        else if (action.allowKing) state.players[t.side].kingHp = 0;
      }
      break;
    }

    // ── 献祭（裁决 B14：机制动作，不可献祭自身）
    case 'sacrifice': {
      let targets = yield* resolveTargets(state, ctx, action.target || { kind: 'chosenOwnUnit' });
      targets = targets.filter((t) => t.kind === 'unit' && t.unit !== ctx.source);
      for (const t of targets) {
        /**
         * 记下被献祭的单位：同一条效果链里后面还要用它
         * （鲜血祭典按它的攻击力回复、恶魔虚影按次数成长）。
         */
        ctx.sacrificed = {
          uid: t.unit.uid, cardId: t.unit.cardId, atk: t.unit.atk || 0, hp: t.unit.hp || 0, side: t.unit.side,
        };
        destroyUnit(state, t.unit, 'sacrifice');
      }
      break;
    }

    // ── 抽牌
    case 'draw': {
      const side = resolveSide(action.side, me);
      // 「其每具有一个词条，抽一张牌」这类需要看目标 —— 先解析目标再算数量
      let n;
      if (action.target) {
        const targets = yield* resolveTargets(state, ctx, action.target);
        n = resolveAmount(state, ctx, action.amount, targets[0]);
      } else {
        n = resolveAmount(state, ctx, action.amount);
      }
      drawCards(state, side, n);
      break;
    }

    // ── 费用 / 费用上限
    case 'gainMana': {
      gainMana(state, resolveSide(action.side, me), action.amount);
      break;
    }
    case 'gainManaCap': {
      gainManaCap(state, resolveSide(action.side, me), action.amount);
      break;
    }

    // ── 单位 / 国王数值操作
    case 'heal': {
      const targets = yield* resolveTargets(state, ctx, action.target);
      for (const t of targets) {
        if (t.kind === 'unit') healUnit(state, t.unit, resolveAmount(state, ctx, action.amount, t));
        else if (t.kind === 'king') {
          // mode:'halfLost' = 回复「已损失生命值的一半」（卡牌「紧急包扎」），向上取整
          let amount = resolveAmount(state, ctx, action.amount, t);
          if (action.mode === 'halfLost') {
            const p = state.players[t.side];
            amount = Math.ceil(Math.max(0, p.kingMaxHp - p.kingHp) / 2);
          }
          healKing(state, t.side, amount);
        }
      }
      break;
    }
    case 'buffAtk': {
      const targets = yield* resolveTargets(state, ctx, action.target);
      for (const t of targets) {
        if (t.kind === 'unit') buffAtk(state, t.unit, resolveAmount(state, ctx, action.amount, t));
      }
      break;
    }
    case 'buffMaxHp': {
      const targets = yield* resolveTargets(state, ctx, action.target);
      for (const t of targets) {
        if (t.kind === 'unit') buffMaxHp(state, t.unit, resolveAmount(state, ctx, action.amount, t));
      }
      break;
    }

    /**
     * 一次性 +/- 攻防（卡牌「骨折：一名敌人获得-2⚔-1♥」）。
     *
     * 为什么需要这个 op：攻击力和生命上限必须作用在**同一个**目标上，
     * 而每个动作各自解析目标 —— 拆成 buffAtk + debuffMaxHp 会让玩家选两次。
     * 正面数值走 buff*，负数走 debuff*（只有减上限需要处理被打死的情况）。
     */
    case 'modifyStats': {
      const targets = yield* resolveTargets(state, ctx, action.target);
      for (const t of targets) {
        if (t.kind !== 'unit' || t.unit.removed) continue;
        const atk = resolveAmount(state, ctx, action.atk, t);
        const maxHp = resolveAmount(state, ctx, action.maxHp, t);
        const hpBefore = t.unit.hp;
        if (atk) buffAtk(state, t.unit, atk);
        if (maxHp > 0) buffMaxHp(state, t.unit, maxHp);
        else if (maxHp < 0) debuffMaxHp(state, t.unit, -maxHp);
        queueHpLost(state, t.unit, hpBefore);
      }
      break;
    }

    /**
     * 把数值**设为固定值**（卡牌「永恒秘典：回合开始:♥变为4」）。
     * 与 modifyStats 的区别：那是加减，这是设值。
     * `maxHp` 省略时只改当前生命、不动上限。
     */
    case 'setStats': {
      const targets = yield* resolveTargets(state, ctx, action.target);
      for (const t of targets) {
        if (t.kind !== 'unit' || t.unit.removed) continue;
        const hpBefore = t.unit.hp;
        setUnitStats(state, t.unit, {
          hp: action.hp !== undefined ? resolveAmount(state, ctx, action.hp, t) : undefined,
          maxHp: action.maxHp !== undefined ? resolveAmount(state, ctx, action.maxHp, t) : undefined,
          atk: action.atk !== undefined ? resolveAmount(state, ctx, action.atk, t) : undefined,
        });
        queueHpLost(state, t.unit, hpBefore);
      }
      break;
    }

    /**
     * **变形**：把目标单位就地变成 action.cardId 那张牌（卡牌「魔术师：让一名敌人变为 令牌[兔子]」）。
     *
     * 与 setStats 的区别：setStats 只改数值，名字/词条/异能都留在原单位身上；
     * transform 是整只换掉（作者 2026-09 裁决：「应该将敌方场上的一个单位变为 令牌[兔子]，
     * 而不是只改变攻击力和生命」）。细节口径见 mechanics.js 的 transformUnit。
     */
    case 'transform': {
      const targets = yield* resolveTargets(state, ctx, action.target);
      for (const t of targets) {
        if (t.kind !== 'unit' || t.unit.removed) continue;
        transformUnit(state, t.unit, action.cardId);
      }
      break;
    }

    /**
     * 给国王附着一个永久被动（卡牌「战略纵深」）。
     * 可以叠加 —— 打两次就是每次友方单位被消灭抽两张牌。
     */
    case 'attachKingEffect': {
      const side = resolveSide(action.side, me);
      const p = state.players[side];
      if (!Array.isArray(p.kingEffects)) p.kingEffects = [];
      p.kingEffects.push(...(action.effects || []));
      log(state, { type: 'king-effect-attached', side, effects: (action.effects || []).map((e) => e.trigger) });
      break;
    }

    // ── 冻结（作者补充规则）：下一次攻击不进行，然后解除冻结
    /**
     * 「友方国王本回合获得无敌」（阵营超能力「庇佑」）。
     * 国王不是单位，挂不了单位词条 -> 标记记在玩家对象上，只在**本回合**生效
     * （damage.js 的王伤分支比对 state.turn；必中类伤害仍可穿透，与单位无敌同口径）。
     */
    case 'kingInvincible': {
      const side = resolveSide(action.side, me);
      state.players[side].kingInvincibleTurn = state.turn;
      log(state, { type: 'king-invincible', side, turn: state.turn });
      break;
    }
    /**
     * 炎帝「净莲妖火」：友方国王**下次**受到的伤害为 0（一次性，不是整回合）。
     * 结算点在 damage.js 的王伤分支，扣血之前。
     */
    case 'kingShield': {
      const side = resolveSide(action.side === undefined ? 'controller' : action.side, me);
      state.players[side].kingShieldOnce = true;
      log(state, { type: 'king-shield-armed', side });
      break;
    }

    /**
     * 「敌方下回合无法使用锦囊牌」（炎帝「天火三玄变」）。
     * 锁的是**那一方自己的下一个回合**，所以记 `spellLockTurn = 当前回合 + 1`。
     */
    case 'spellLock': {
      const side = resolveSide(action.side === undefined ? 'opponent' : action.side, me);
      state.players[side].spellLockTurn = state.turn + 1;
      log(state, { type: 'spell-lock', side, turn: state.turn + 1 });
      break;
    }

    /**
     * 炎帝「陨落心炎」用到的异火抽取：从**异火堆**里抽一张进手牌。
     * 异火堆不自动补，抽干就没了（作者裁定②）。
     */
    case 'drawFlame': {
      const side = resolveSide(action.side === undefined ? 'controller' : action.side, me);
      const n = resolveAmount(state, ctx, action.count === undefined ? 1 : action.count);
      for (let i = 0; i < n; i++) {
        if (!drawFlame(state, side)) break;
      }
      break;
    }

    /** 炎帝「佛怒火莲」：重置异火堆（复原成五种各一张、共 5 张） */
    case 'resetFlamePile': {
      const side = resolveSide(action.side === undefined ? 'controller' : action.side, me);
      resetFlamePile(state, side);
      break;
    }

    /**
     * 「打出异火之后检查佛怒火莲能否入手」（作者 2026-10-31 裁定：每次打出异火都检查、无次数限制）。
     * 单独做成 op，是因为「打出锦囊之后」这一刻只有 play.js 知道。
     */
    case 'checkFlameLotus': {
      const side = resolveSide(action.side === undefined ? 'controller' : action.side, me);
      checkFlameLotus(state, side);
      break;
    }


    case 'freeze': {
      const targets = yield* resolveTargets(state, ctx, action.target);
      for (const t of targets) {
        if (t.kind === 'unit' && !t.unit.removed) freezeUnit(state, t.unit);
      }
      break;
    }

    /**
     * 「控制」一名敌方单位（心驭阵营，作者 2026-10-24）。
     *
     * 控制 = 换主人 + 搬到控制者那一侧（见 board.js 的 controlUnit），
     * 从此它就是**这一方的单位**：交战时打它原来的队友、能被献祭、国王伤害照算。
     *
     * 两个可选参数：
     *   · freeze: true            —— 顺带冻结（它下一次攻击不进行）
     *   · returnAtTurnStart: true —— 下个回合开始时还回**原主人**手牌（魔醉の臣服）
     */
    case 'control': {
      const targets = yield* resolveTargets(state, ctx, action.target || { kind: 'chosenEnemyUnit' });
      for (const t of targets) {
        if (t.kind !== 'unit' || t.unit.removed) continue;
        const moved = controlUnit(state, t.unit, me, { cardId: ctx.card ? ctx.card.id : null });
        if (!moved) {
          // 没位置 / 扎根：牌打出来了但这一下没成，日志要说清楚（不静默吞掉）
          log(state, { type: 'control-failed', uid: t.unit.uid, name: t.unit.name, reason: 'no-slot-or-rooted' });
          continue;
        }
        if (action.freeze) freezeUnit(state, t.unit);
        if (action.returnAtTurnStart) {
          if (!Array.isArray(state.controlReturns)) state.controlReturns = [];
          state.controlReturns.push({
            uid: t.unit.uid,
            atTurn: state.turn + 1,
            owner: t.unit.charmOrigin,
          });
        }
      }
      break;
    }

    /**
     * 「选择一个单位，指定另一个单位与其战斗」（心驭「人性の爱」）。
     *
     * 两问：先选 A（双方任意单位），再选 B（任意单位，排除 A）。
     * 「战斗」= 两人同时互砍一次（与开战同一条伤害管线）：
     *   伤害先各自算出来再落地，所以同归于尽也算双方都出手了。
     * 之后由卡牌自己再写 draw 1（作者卡面就是这么拆的）。
     */
    case 'duel': {
      const first = yield* resolveTargets(state, ctx, action.target || { kind: 'chosenAnyUnit' });
      const a = first.length && first[0].kind === 'unit' ? first[0].unit : null;
      if (!a || a.removed) break;
      // 第二问：把上一步选中的目标从 ctx 里摘掉，否则引擎会以为「已经选好了」
      const sub = { ...ctx, chosenTargetUid: null, chosenTargetIsKing: false, chosenTargetKingSide: undefined };
      // 第二问的选择器：数据里写的那份 + **强制**排除刚刚选中的 A
      //（写在数据里迟早会漏；「不能选同一个」是这条效果的定义，不是卡面参数）
      const secondSpec = Object.assign(
        { kind: 'chosenAnyUnit' },
        action.second || {},
        { excludeUid: a.uid, prompt: action.prompt || ('让谁和「' + a.name + '」战斗') },
      );
      const second = yield* resolveTargets(state, sub, secondSpec);
      const b = second.length && second[0].kind === 'unit' ? second[0].unit : null;
      if (!b || b.removed || b.uid === a.uid) break;
      duelUnits(state, ctx, a, b);
      break;
    }

    /**
     * 「额外攻击一次」——**立即**用目标单位打一次（卡牌「咖啡豆」「狂犬病」「黑龙」）。
     *
     * 与「双重打击」的区别：那是**交战之后**的追加，这里是当下立刻打。
     * 每单位每回合仍然最多额外攻击一次（裁决 B10），走 state.extraAttackUsed。
     * 实际的开战结算原语在 engine.js，通过 api 回调进来（避免 effects → engine 反向依赖）。
     */
    case 'extraAttack': {
      if (!ctx.api || !ctx.api.extraAttack) throw new Error('缺少 extraAttack api');
      const targets = yield* resolveTargets(state, ctx, action.target || { kind: 'chosenOwnUnit' });
      for (const t of targets) {
        if (t.kind !== 'unit' || t.unit.removed) continue;
        // yield*：额外攻击本身是 generator 链（开战结算原语），这里把可能的挂起往上传
        yield* ctx.api.extraAttack(state, t.unit);
      }
      break;
    }

    /**
     * 封印一个单位（卡牌「禁军」「大封印碑」「卫兵」）。
     * 作者裁决 D62：**除攻击力与生命之外的一切失效**（异能含遗言 / 词条 / 光环），
     * 永久到离场。见 `stats.js` 的 `sealUnit`。
     */
    case 'seal': {
      const targets = yield* resolveTargets(state, ctx, action.target || { kind: 'chosenEnemyUnit' });
      for (const t of targets) if (t.kind === 'unit') sealUnit(state, t.unit, action.reason || 'seal');
      break;
    }

    /**
     * 线路封锁（卡牌「氢弹：令平地不可放置单位一回合」）。
     * `turns: 1` 表示「施放当回合 + 下一个回合」—— 因为锦囊是在放置阶段之后打的，
     * 只锁当回合等于没锁，真正生效的是下一回合的放置阶段。
     */
    case 'lockLane': {
      const lanes = action.lanes || (action.lane ? [action.lane] : []);
      if (lanes.length === 0) throw new Error('lockLane 需要 lane 或 lanes');
      const turns = action.turns === undefined ? 1 : resolveAmount(state, ctx, action.turns);
      for (const l of lanes) {
        if (!LANES.includes(l)) throw new Error(`lockLane: 未知线路 ${l}`);
        state.laneLocks[l] = state.turn + turns;
      }
      log(state, { type: 'lane-lock', lanes, until: state.turn + turns });
      break;
    }

    /**
     * 弃掉「刚刚被抽到的那几张牌」（卡牌「希佩尔海军上将号：敌方抽牌时,将其弃置」）。
     * 牌从触发 payload 的 `cards` 里来 —— 由 mechanics.drawCards 广播。
     * 默认弃**抽牌方**的牌。
     */
    case 'discardDrawn': {
      const side = resolveSide(action.side === undefined ? 'opponent' : action.side, me);
      const cards = (ctx.payload && ctx.payload.cards) || [];
      const p = state.players[side];
      let n = 0;
      for (const cardId of cards) {
        const idx = p.hand.findIndex((c) => c.cardId === cardId);
        if (idx < 0) continue;
        const [gone] = p.hand.splice(idx, 1);
        state.discard.push(gone.cardId);
        n++;
      }
      log(state, { type: 'discard-drawn', side, count: n });
      break;
    }

    /**
     * 牌堆操作（卡牌「回收」把手牌洗回牌组、「利波尔德」把敌方锦囊返回牌堆顶）。
     * from: 'hand' | 'board'      to: 'top' | 'shuffle'
     * `count` 指定张数时会**让玩家挑**（不指定就是符合条件的一整批）。
     */
    case 'returnToDeck': {
      const side = resolveSide(action.side, me);
      const p = state.players[side];
      const from = action.from || 'hand';
      const to = action.to || 'top';
      const match = action.cardFilter
        ? (c) => {
          const d = state.cardLib[c.cardId] || {};
          if (action.cardFilter.type && d.type !== action.cardFilter.type) return false;
          if (action.cardFilter.spellKind && d.spellKind !== action.cardFilter.spellKind) return false;
          return true;
        }
        : () => true;

      if (from === 'hand') {
        const pool = p.hand.filter(match);
        const want = action.count === undefined
          ? pool.length
          : Math.max(0, Math.min(pool.length, resolveAmount(state, ctx, action.count)));
        const picked = [];
        while (picked.length < want && pool.length > 0) {
          if (pool.length === 1 || want === pool.length) { picked.push(pool.shift()); continue; }
          const answer = yield {
            type: 'chooseHandCard',
            side,
            prompt: action.prompt || '选择要放回牌组的牌',
            options: pool.map((c) => ({
              iid: c.iid,
              label: (state.cardLib[c.cardId] && state.cardLib[c.cardId].name) || c.cardId,
            })),
          };
          let idx = pool.findIndex((c) => c.iid === (answer && answer.iid));
          if (idx < 0) idx = 0;
          picked.push(pool.splice(idx, 1)[0]);
        }
        const ids = new Set(picked.map((c) => c.iid));
        p.hand = p.hand.filter((c) => !ids.has(c.iid));
        returnCardsToDeck(state, picked.map((c) => c.cardId), to);
      } else if (from === 'board') {
        const targets = yield* resolveTargets(state, ctx, action.target || { kind: 'chosenEnemyUnit' });
        for (const t of targets) {
          if (t.kind !== 'unit' || t.unit.removed) continue;
          const cardId = t.unit.cardId;
          vanishUnit(state, t.unit, 'return-to-deck');
          returnCardsToDeck(state, [cardId], to);
        }
      }
      break;
    }

    /**
     * 改手牌的**费用**（卡牌「神秘礼物」「僵尸」，作者裁定可以有「-1 花费」）。
     * 作用对象是发牌方手牌里符合 cardFilter 的那些；不写 cardFilter 就是全部手牌。
     */
    case 'modifyHandCost': {
      const side = resolveSide(action.side, me);
      const p = state.players[side];
      const delta = resolveAmount(state, ctx, action.amount);
      let n = 0;
      for (const c of p.hand) {
        const d = state.cardLib[c.cardId];
        if (!d) continue;
        if (action.cardFilter) {
          if (action.cardFilter.type && d.type !== action.cardFilter.type) continue;
          if (action.cardFilter.spellKind && d.spellKind !== action.cardFilter.spellKind) continue;
        }
        c.costDelta = (c.costDelta || 0) + delta;
        n++;
      }
      log(state, { type: 'hand-cost', side, delta, count: n });
      break;
    }

    // ── 召唤衍生物
    case 'summon': {
      if (!ctx.api || !ctx.api.summonToken) throw new Error('缺少 summonToken api');
      const side = resolveSide(action.side, me);
      let lane = action.lane || ctx.chosenLane;
      let row = action.row || 'front';
      // 没写死落点 -> 问落点（真人挂起等他点格子，AI 取第一个合法格）
      if (!lane) {
        const pick = yield* askSummonCell(ctx, side, action.cardId, action.prompt);
        if (pick) { lane = pick.lane; row = pick.row; }
      }
      ctx.api.summonToken(state, {
        cardId: action.cardId, side, lane, row,
        modify: action.modify || null,
      });
      break;
    }

    /**
     * 「下个大回合开始时召唤」（阵营超能力「召唤仪式」）。
     * 这里只排队；真正的召唤在 turns.js 的 onTurnStart 里做
     * （那时才是「大回合开始」的唯一时刻，也才保证只结算一次）。
     */
    case 'delayedSummon': {
      const side = resolveSide(action.side, me);
      // 落点在打出时就选好（下个大回合开始时无人可问：那一刻是自动阶段）
      const spot = yield* askSummonCell(ctx, side, action.cardId, action.prompt);
      queueDelayedSummon(state, side, action.cardId, resolveAmount(state, ctx, action.delay === undefined ? 1 : action.delay), spot);
      break;
    }

    /**
     * 召唤到**手牌**（作者补充规则：卡面里带下划线的「召唤」＝加入手牌）。
     * 与 summon 的区别：不落地，只造一张手牌实例。
     */
    case 'summonToHand': {
      if (!ctx.api || !ctx.api.giveCardToHand) throw new Error('缺少 giveCardToHand api');
      const side = resolveSide(action.side, me);
      const n = resolveAmount(state, ctx, action.count || 1);
      const modify = resolveSummonModify(state, ctx, action.modify);
      for (let i = 0; i < n; i++) {
        ctx.api.giveCardToHand(state, {
          cardId: action.cardId, side, modify,
        });
      }
      break;
    }

    /**
     * 「立即进入下个回合」（派对阵营「小丑」）。
     * 把本回合剩下的阶段跑完（含开战）再进入下一回合，
     * 走的就是会话里「结束回合」那条路（turns.js 的 advance 串）。
     * 开战中途挂起（强化士兵这类要问人）时立刻停手，
     * 答完由挂起协议与界面接着推。
     */
    case 'endTurnNow': {
      if (!ctx.api || !ctx.api.endTurnNow) throw new Error('缺少 endTurnNow api');
      ctx.api.endTurnNow(state);
      break;
    }

    /**
     * 「召唤一张随机的令牌」（派对阵营「惊喜」）。
     * 从卡库里带 token 标记的牌里随机抽一张加进手牌；
     * 原料（rawMaterial）、归属别的阵营的令牌、以及标了
     * noRandomSummon 的牌都不进池子（否则会抽到别人家的异火）。
     * 用 state.rng，因此同种子同回放。
     */
    case 'summonRandomToken': {
      if (!ctx.api || !ctx.api.giveCardToHand) throw new Error('缺少 giveCardToHand api');
      const side = resolveSide(action.side, me);
      const n = resolveAmount(state, ctx, action.count || 1);
      const myFaction = state.players[side] && state.players[side].faction;
      const pool = Object.keys(state.cardLib || {})
        .filter((id) => {
          const c = state.cardLib[id];
          if (!c || !c.token || c.rawMaterial || c.noRandomSummon) return false;
          if (c.faction && c.faction !== myFaction) return false;
          return true;
        })
        .sort();
      if (!pool.length) break;
      const modify = resolveSummonModify(state, ctx, action.modify);
      for (let i = 0; i < n; i++) {
        const cardId = pool[nextInt(state.rng, pool.length)];
        ctx.api.giveCardToHand(state, { cardId, side, modify });
      }
      break;
    }

    /**
     * 「移动」——卡牌「转移：移动一名队友」。
     *
     * 两步选择：先选移谁（target 选择器），再选移到哪条线路。
     * 目的地已经写死（action.lane）或调用方直接指定（ctx.chosenLane）时不再问。
     * 「扎根」的单位移不动（canMoveTo 会挡掉）。
     */
    case 'move': {
      const targets = yield* resolveTargets(state, ctx, action.target || { kind: 'chosenOwnUnit' });
      for (const t of targets) {
        if (t.kind !== 'unit' || t.unit.removed) continue;
        const isRootedFn = (u) => hasRooted(state, u);

        if (action.lane) {
          moveUnitToLane(state, t.unit, action.lane, { isRooted: isRootedFn });
          continue;
        }
        const lanes = LANES.filter((l) => canMoveTo(state, t.unit, l, { isRooted: isRootedFn }));
        if (lanes.length === 0) continue;
        const answer = yield {
          type: 'chooseLane',
          side: me,
          prompt: action.prompt || `把「${t.unit.name}」移到哪条线路`,
          options: lanes.map((l) => ({ lane: l, label: LANE_NAME[l] })),
        };
        if (answer && answer.lane) moveUnitToLane(state, t.unit, answer.lane, { isRooted: isRootedFn });
      }
      break;
    }

    /**
     * 弃置手牌（卡牌「第5伞兵旅：回合开始:抽两张牌,弃置一张手牌」）。
     * 需要挑选时会向驱动器提问；autoResolveChoices 下取第一张。
     */
    case 'discard': {
      const side = resolveSide(action.side, me);
      const n = action.amount || 1;
      for (let i = 0; i < n; i++) {
        const p = state.players[side];
        if (!p.hand.length) break;
        let pickedIid = null;
        if (p.hand.length > 1) {
          /**
           * 真人那一侧**必须自己选**（作者 2026-10-25：「弃置手牌时应该是选择一张手牌」）。
           *
           * 自动代答的口径是「取第一个选项」，于是「弃置一张手牌」实际变成了
           * 「弃掉手牌最左边那张」——玩家从头到尾没被问过。
           * 判据与 askSummonCell / targets.js 的 askHumanFor 同源：
           * 真人 → 带 noAuto 挂起等人；AI 那一侧照旧取第一张（回放/锁步同一条路）。
           */
          const humanSide = state.humanSide === undefined ? 0 : state.humanSide;
          const answer = yield {
            type: 'chooseHandCard',
            side,
            prompt: action.prompt || '选择要弃置的手牌',
            noAuto: side === humanSide || undefined,
            options: p.hand.map((c) => ({
              iid: c.iid,
              label: (state.cardLib[c.cardId] && state.cardLib[c.cardId].name) || c.cardId,
            })),
          };
          pickedIid = answer ? answer.iid : null;
        }
        let idx = p.hand.findIndex((c) => c.iid === pickedIid);
        if (idx < 0) idx = 0;
        const [gone] = p.hand.splice(idx, 1);
        state.discard.push(gone.cardId);
        // iid 一并记进日志：界面靠它定位「飞出去的是哪一张」（手牌里的 iid 是唯一的）
        log(state, { type: 'discard', side, cardId: gone.cardId, iid: gone.iid });
      }
      break;
    }

    /**
     * 永久授予一个词条（卡牌「狂犬病：一名队友获得疾病」）。
     * 与光环不同：写进单位本身，来源离场也不会消失。
     */
    /**
     * 选 N 条线路（极寒「冰刃出击」的两条相邻线路、「冰轮旋舞」的一条线）。
     *
     * 复用已有的 chooseLane 交互（与 move 选目的地同一条请求），界面侧零改动：
     * 逐次提问，第 2 条起在相邻模式下按已选线路过滤候选。
     * 结果写进 ctx.chosenLanes，供紧随其后的 chosenLanesEnemyUnits 取用。
     */
    case 'chooseLanes': {
      const count = Math.max(1, action.count || 1);
      const picked = [];
      for (let i = 0; i < count; i++) {
        let cands = LANES.filter((l) => picked.indexOf(l) < 0);
        if (action.adjacent && picked.length > 0) {
          // 「两条相邻线路」= 与已选的每一条都相邻（四线成链，只有三组相邻对）
          cands = cands.filter((l) => picked.every((p) => ADJACENT_LANES[p].indexOf(l) >= 0));
        }
        if (cands.length === 0) break;
        if (cands.length === 1) { picked.push(cands[0]); continue; }
        const answer = yield {
          type: 'chooseLane',
          side: me,
          prompt: action.prompt || '选择一条线路',
          options: cands.map((l) => ({ lane: l, label: LANE_NAME[l] })),
        };
        if (!answer || !answer.lane) break;
        picked.push(answer.lane);
      }
      ctx.chosenLanes = picked;
      break;
    }

    /**
     * 解除**所有**单位的冻结（极寒「寒星追」）。
     * 冻结是状态标记（keywords.js 的 isFrozen），这里直接把 marker 摘掉。
     */
    case 'clearFreeze': {
      let n = 0;
      for (const u of allUnits(state)) {
        if (!isFrozen(u)) continue;
        u.marks = (u.marks || []).filter((m) => m.type !== 'freeze');
        n++;
      }
      if (n > 0) log(state, { type: 'clear-freeze', count: n });
      break;
    }

    /**
     * 给单位附着一个永久异能（炼狱「黑曜石」、罪恶「色欲」）。
     * 与 attachKingEffect 同族：写进 unit.effects，来源离场不影响。
     * 目标默认 compoundTarget：调用方（compound）已经选好的那名队友。
     */
    case 'attachEffect': {
      const targets = yield* resolveTargets(state, ctx, action.target || { kind: 'compoundTarget' });
      for (const t of targets) {
        if (t.kind !== 'unit' || t.unit.removed) continue;
        if (!Array.isArray(t.unit.effects)) t.unit.effects = [];
        t.unit.effects.push(...(action.effects || []));
        log(state, { type: 'effect-attached', uid: t.unit.uid, effects: (action.effects || []).map((e) => e.trigger) });
      }
      break;
    }

    /**
     * 随机弃置敌方一张手牌，并把那张牌的**复制**加入我方手牌（罪恶「恶意」）。
     *
     * 随机走 state.rng（回放 / 联机锁步一致）。复制按卡面原值：
     * 只把 cardId 放进手牌，不带原牌身上的临时费用修正。
     */
    case 'stealRandomHand': {
      const from = action.from !== undefined ? resolveSide(action.from, me) : 1 - me;
      const to = action.to !== undefined ? resolveSide(action.to, me) : me;
      const src = state.players[from];
      if (!src || !src.hand.length) break;
      const idx = nextInt(state.rng, src.hand.length);
      const [gone] = src.hand.splice(idx, 1);
      state.discard.push(gone.cardId);
      // 与 discard 同形（带 iid），界面才能把被抢走的那张也播出飞行动画
      log(state, { type: 'discard', side: from, cardId: gone.cardId, iid: gone.iid, stolen: true });
      state.players[to].hand.push({ iid: state.nextIid++, cardId: gone.cardId });
      log(state, { type: 'steal-hand', side: to, from, cardId: gone.cardId });
      break;
    }

    case 'grantKeyword': {
      const targets = yield* resolveTargets(state, ctx, action.target);
      for (const t of targets) {
        if (t.kind !== 'unit' || t.unit.removed) continue;
        grantKeyword(state, t.unit, action.keyword, action.x || 0,
          { untilTurn: action.untilTurnEnd ? state.turn : null });
      }
      break;
    }
    /**
     * 「选择N个词条，一名队友获得它们，X=2」（炎帝「大天造化掌」）。
     *
     * `exclude` 里是不能选的词条（无敌 / 祝福X）；每次只列还没选过的。
     *
     * ⚠ 还有一份**全局默认排除表** `KEYWORDS_NOT_GRANTABLE`（作者 2026-11-01：
     *   「以后所有选择加词条的卡默认不能选择这些」）：无敌 / 祝福 / 水生 / 先制 /
     *   冻结 / 融合 / 融合进化 / 无法攻击 / 陷阱。卡牌自己写的 `exclude` 只能
     *   在它上面**追加**，不能把默认排除的再放回来 —— 否则每张卡都要抄一遍九条，
     *   以后加新词条还得回头改所有卡。
     */
    case 'chooseKeywords': {
      const targets = yield* resolveTargets(state, ctx, action.target);
      const unit = targets.find((t) => t.kind === 'unit' && t.unit && !t.unit.removed);
      const n = action.count || 1;
      const x = action.x === undefined ? 0 : action.x;
      const exclude = KEYWORDS_NOT_GRANTABLE.concat(action.exclude || []);
      const picked = [];
      for (let i = 0; i < n; i++) {
        const options = Object.keys(KEYWORD_DEFS)
          .filter((id) => exclude.indexOf(id) < 0 && picked.indexOf(id) < 0)
          .map((id) => ({ id, label: (KEYWORD_DEFS[id] && KEYWORD_DEFS[id].name) || id }));
        if (!options.length) break;
        const answer = yield {
          type: 'chooseKeyword',
          side: me,
          prompt: action.prompt || ('选择第 ' + (i + 1) + ' 个词条'),
          options,
        };
        const id = answer && answer.id && options.some((o) => o.id === answer.id) ? answer.id : options[0].id;
        picked.push(id);
      }
      if (unit) for (const id of picked) grantKeyword(state, unit.unit, id, x);
      log(state, { type: 'keyword-granted', side: me, uid: unit ? unit.unit.uid : null, keywords: picked, x });
      break;
    }


    /**
     * 「一名队友本回合获得无敌并+2生命」（上帝阵营超能力「圣经」）。
     *
     * 为什么要合成一个 op：每个动作各自解析目标，拆成 grantKeyword + buffMaxHp
     * 会让玩家把同一个队友选两次（targets.js 只在调用方预先给了
     * ctx.chosenTargetUid 时才复用目标）。合成后只问一次，也就只记一条答案。
     */
    case 'grantKeywordBuff': {
      const targets = yield* resolveTargets(state, ctx, action.target);
      for (const t of targets) {
        if (t.kind !== 'unit' || t.unit.removed) continue;
        if (action.keyword) {
          grantKeyword(state, t.unit, action.keyword, action.x || 0,
            { untilTurn: action.untilTurnEnd ? state.turn : null });
        }
        if (action.maxHp) buffMaxHp(state, t.unit, resolveAmount(state, ctx, action.maxHp, t));
        if (action.atk) buffAtk(state, t.unit, resolveAmount(state, ctx, action.atk, t));
      }
      break;
    }

    /**
     * 把一名敌方单位「置入你的手牌」（卡牌「战时盟国」）。
     *
     * 按「离场但不算被消灭」处理：不触发它的 onDeath，
     * 也不触发对方国王的「友方单位被消灭时」被动 —— 它只是换了个地方。
     */
    case 'stealToHand': {
      const targets = yield* resolveTargets(state, ctx, action.target || { kind: 'chosenEnemyUnit' });
      for (const t of targets) {
        if (t.kind !== 'unit' || t.unit.removed) continue;
        const stolen = t.unit;
        const cardId = stolen.cardId;
        vanishUnit(state, stolen, 'steal');
        state.players[me].hand.push({ iid: state.nextIid++, cardId });
        log(state, { type: 'steal-to-hand', cardId, side: me });
      }
      break;
    }

    /**
     * 「弹射」——作者裁决：把目标单位**退回其拥有者的手牌**。
     * 「扎根」的单位弹不动（扎根 = 无法被弹射）。
     */
    case 'bounce': {
      const targets = yield* resolveTargets(state, ctx, action.target || { kind: 'chosenEnemyUnit' });
      for (const t of targets) {
        if (t.kind !== 'unit' || t.unit.removed) continue;
        bounceUnit(state, t.unit, {
          isRooted: (u) => hasRooted(state, u),
          // 「回手后保留加成」（作者裁决，卡牌「扫地僧」）
          keepStats: !!action.preserveStats,
        });
      }
      break;
    }

    /**
     * 「重复你上一张打出的锦囊牌的效果」（科学阵营超能力「克隆」U419）。
     *
     * 读 state.players[me].lastSpell：play.js 在锦囊**结算完成后**才把它记成刚打出的这张，
     * 所以结算期间读到的正是上一张。防自我递归：上一张就是当前这张（克隆套克隆）时直接跳过，
     * 否则会无限套娃。子效果按作者口径**重新选目标**（不继承上一张的选择）。
     */
    case 'repeatLastSpell': {
      const p = state.players[me];
      const prevId = p.lastSpell;
      if (!prevId || prevId === p.currentSpell) break;
      const prevDef = state.cardLib && state.cardLib[prevId];
      if (!prevDef || prevDef.type === 'unit') break;
      // 防死循环第二道：上一张自己就是「克隆」类效果时不再往上一层套
      // （否则 克隆 -> 克隆 -> 克隆 ... 无限递归）
      if (JSON.stringify(prevDef.actions || []).indexOf('repeatLastSpell') >= 0) break;
      const sub = { ...ctx, source: null, chosenTargetUid: null, chosenTargetIsKing: false, card: prevDef };
      yield* execActions(state, sub, prevDef.actions || []);
      break;
    }

    /**
     * 「把几件事作用在**同一个**目标上」（剑道阵营超能力「二式剑心」U411：
     * 一名队友攻击力设为4 + 额外攻击一次 + 抽一张牌）。
     *
     * 为什么需要：每个 op 各自解析目标，拆开写会让玩家把同一个队友选三次。
     * 父动作先选一次，把 uid 抄进子 ctx；子动作的 target 必须写
     * `{ kind: compoundTarget }`  那个选择器只读 ctx、永不发起新的交互。
     */
    case 'compound': {
      const picked = yield* resolveTargets(state, ctx, action.target || { kind: 'chosenEnemyTarget' });
      if (picked.length === 0) break;
      const first = picked[0];
      const sub = {
        ...ctx,
        chosenTargetUid: first.kind === 'unit' ? first.unit.uid : null,
        chosenTargetIsKing: first.kind === 'king',
        chosenTargetKingSide: first.kind === 'king' ? first.side : undefined,
      };
      yield* execActions(state, sub, action.actions || []);
      break;
    }

    /**
     * 「下个回合开始时抽一张牌」（科学阵营超能力「前沿科技」U420）。
     * 与 delayedSummon 同族：记在 state.delayedDraws 上，由 turns.js 的 onTurnStart 兑现
     * （兑现点就在延迟召唤旁边，保证两边顺序一致、联机锁步不会分叉）。
     */
    case 'delayedDraw': {
      const side = resolveSide(action.side, me);
      const n = action.n || 1;
      const delay = action.delay === undefined ? 1 : action.delay;
      if (!state.delayedDraws) state.delayedDraws = [];
      state.delayedDraws.push({ side, n, atTurn: state.turn + delay });
      break;
    }

    /**
     * 「随机获得 A 或 B」（科学令牌「新兴研究」U421）。
     * options 里每一项是一组 actions（也可以是裸 actions 数组），用 state.rng 抽一组 
     * 走 rng 才能让联机锁步与回放重放出同一个结果。
     */
    case 'randomOne': {
      const options = action.options || [];
      if (options.length === 0) break;
      const pick = options[nextInt(state.rng, options.length)];
      yield* execActions(state, ctx, pick.actions || pick);
      break;
    }

    /**
     * 「友方手中卡牌-1花费」**永久**（本局剩下的时间）的手牌费用修正，
     * 记在玩家对象上（科学令牌「新兴研究」，做成国王被动后由它调用）。
     */
    case 'permanentHandCost': {
      const side = resolveSide(action.side, me);
      const amount = action.amount === undefined ? -1 : action.amount;
      state.players[side].handCostDelta = (state.players[side].handCostDelta || 0) + amount;
      break;
    }

    /**
     * 「获得+1装甲」= 把装甲词条的 X 加 1（神佑阵营超能力「神使」，作者 2026-10-04 口径）。
     * 不能直接用 grantKeyword  遇到已有同名会被拒，而同名的「+1」正是要叠加。
     */
    case 'buffKeywordX': {
      const targets = yield* resolveTargets(state, ctx, action.target || { kind: 'self' });
      for (const t of targets) {
        if (t.kind !== 'unit' || t.unit.removed) continue;
        buffKeywordX(state, t.unit, action.keyword, action.x === undefined ? 1 : action.x);
      }
      break;
    }

    /**
     * 把攻击力**永久设为 0**（神佑阵营超能力「诅咒」「神罚」）。
     * 作者口径：本局剩下的时间内不能通过任何加成提升攻击力，攻击力只能为 0。
     * 所以走 lockAtk（留 unit.atkLocked 标记），不是简单的 setStats。
     */
    case 'lockAtk': {
      /**
       * `untilTurnEnd: true` = 「本回合所有单位攻击力为 0」（炎帝「六合游身尺」U476）。
       * 这是全场的**临时**状态（effectiveAtk 读 state.atkZeroTurn），
       * 不是 stats.lockAtk 那种把 unit.atkLocked 写死的永久锁攻。
       */
      if (action.untilTurnEnd) {
        state.atkZeroTurn = state.turn;
        log(state, { type: 'atk-zero-turn', turn: state.turn });
        break;
      }
      const targets = yield* resolveTargets(state, ctx, action.target || { kind: 'chosenEnemyUnit' });
      for (const t of targets) {
        if (t.kind !== 'unit' || t.unit.removed) continue;
        lockAtk(state, t.unit, action.value === undefined ? 0 : action.value);
      }
      break;
    }

    /**
     * 「友方国王本回合每次受伤-2」（神佑阵营超能力「祈祷」U423）。
     * 记在玩家对象上、按回合失效，不是一次性消耗  一次施放管本回合的每一次受伤。
     * damage.js 的国王分支读它（先扣减、再看神使转移）。
     */
    case 'kingDamageReduce': {
      const side = resolveSide(action.side, me);
      state.players[side].kingDamageReduce = { amount: action.amount || 0, turn: state.turn };
      break;
    }


    /**
     * 炼金：解禁（U432） 友方国王获「可在自己的单位回合打出超能力锦囊牌」。
     * 整局有效，所以写玩家级标记（play.js 的阶段校验读它）。
     */
    case 'unlockAlchemySpells': {
      const side = resolveSide(action.side, me);
      state.players[side].alchemyUnlock = true;
      log(state, { type: 'alchemy-unlock', side });
      break;
    }

    /**
     * 炼金：炼金潮（U433） 本回合友方打出非原料锦囊时抽一张牌。
     * 这里只记本回合的标记，真正的抽牌在 play.js 的 runSpellWithWatchers 里结算。
     */
    case 'alchemyTide': {
      const side = resolveSide(action.side, me);
      state.players[side].alchemyTideTurn = state.turn;
      log(state, { type: 'alchemy-tide-start', side, turn: state.turn });
      break;
    }

    /**
     * 炼金：未收录粉尘（U431） 选择 2 张原料加入手牌，使其花费为 0。
     * 作者 2026-10-07 口径：被选中的原料不管打出还是参与组合都是零费，
     * 所以直接把 costDelta 压到 -cost（costOf 求和时会算成 0）。
     * 原料堆里没有这种原料就跳过（作者 Q3：堆会抽空）。
     */
    case 'addRawMaterials': {
      const side = resolveSide(action.side, me);
      const n = action.amount || 2;
      for (let i = 0; i < n; i++) {
        const pile = state.players[side].rawPile || [];
        const kinds = RAW_MATERIAL_IDS.filter((id) => pile.indexOf(id) >= 0);
        if (!kinds.length) {
          log(state, { type: 'raw-material-empty', side });
          break;
        }
        let picked = kinds[0];
        if (kinds.length > 1) {
          const answer = yield {
            type: 'chooseRawMaterial',
            side,
            prompt: action.prompt || '选择一张原料',
            options: kinds.map((id) => ({
              cardId: id,
              label: ((state.cardLib[id] && state.cardLib[id].name) || id) + ' x' + pile.filter((x) => x === id).length,
            })),
          };
          picked = (answer && answer.cardId) || kinds[0];
        }
        takeRawMaterial(state, side, picked, { free: action.free !== false });
      }
      break;
    }
    /**
     * 「复制」（精通技能，作者 2026-10-24）：打出时，在场上召唤本单位的同名卡牌。
     * 只召唤**不出**打出效果 —— 否则复制出来的那张又带「复制」，会无限繁殖。
     */
    case 'summonSelf': {
      const src = ctx.source;
      if (!src || src.removed) break;
      if (!ctx.api || !ctx.api.summonToken) throw new Error('缺少 summonToken api');
      const side = resolveSide(action.side === undefined ? 'controller' : action.side, me);
      const unit = ctx.api.summonToken(state, {
        cardId: src.cardId, side, lane: src.lane, row: src.row, silent: true,
      });
      log(state, { type: 'summon-self', side, cardId: src.cardId, uid: unit ? unit.uid : null });
      break;
    }

    /** 「无尽」（精通技能）：把友方国王的生命**设为** amount（作者 2026-10-24） */
    case 'setKingHp': {
      const side = resolveSide(action.side === undefined ? 'controller' : action.side, me);
      const p = state.players[side];
      const v = resolveAmount(state, ctx, action.amount === undefined ? 1 : action.amount);
      p.kingHp = Math.max(0, Math.min(p.kingMaxHp || 20, Number(v) || 0));
      log(state, { type: 'set-king-hp', side, hp: p.kingHp });
      break;
    }

    /**
     * 「湮灭」（精通技能）：弃置**敌方手中**所有的单位牌（作者 2026-10-24）。
     * 只弃单位牌，锦囊留着。
     */
    case 'discardHandUnits': {
      const side = resolveSide(action.side === undefined ? 'opponent' : action.side, me);
      const p = state.players[side];
      const keep = [];
      let n = 0;
      for (const c of p.hand) {
        const d = state.cardLib[c.cardId];
        if (d && d.type === 'unit') {
          state.discard.push(c.cardId);
          n++;
          log(state, { type: 'discard', side, cardId: c.cardId, iid: c.iid, from: 'fuse-hand' });
        } else {
          keep.push(c);
        }
      }
      p.hand = keep;
      log(state, { type: 'discard-hand-units', side, count: n });
      break;
    }

    default:
      throw new Error(`未知的效果 op: ${action.op}`);
  }
}

/** `conditional` op 的条件求值 */
export function evalCondition(state, ctx, cond) {  if (!cond) return false;
  if (typeof cond === 'function') return !!cond(state, ctx);
  const me = ctx.controller;
  // 「若回合数 ≥ N」/「若友方国王生命 ≤ N」（精通技能，作者 2026-10-24）——
  // 这两个不看 compare，直接按字段判定
  if (cond.turnAtLeast !== undefined) return state.turn >= cond.turnAtLeast;
  if (cond.ownKingHpAtMost !== undefined) return state.players[me].kingHp <= cond.ownKingHpAtMost;
  const own = allUnits(state).filter((u) => u.side === me).length;
  const foe = allUnits(state).filter((u) => u.side !== me).length;
  switch (cond.compare) {
    /**
     * 场上（某方）单位数够不够 `n` 个。`excludeSource: true` 时不把效果来源自己
     * 算进去 —— 献祭类效果的候选本来就把"自己"排除了（裁决 B14：不可献祭自身）。
     */
    case 'ownUnitsGE': {
      let list = allUnits(state).filter((u) => u.side === me);
      if (cond.excludeSource && ctx.source) list = list.filter((u) => u !== ctx.source);
      return list.length >= (cond.n === undefined ? 1 : cond.n);
    }
    case 'foeUnitsGE': {
      let list = allUnits(state).filter((u) => u.side !== me);
      if (cond.excludeSource && ctx.source) list = list.filter((u) => u !== ctx.source);
      return list.length >= (cond.n === undefined ? 1 : cond.n);
    }
    case 'enemiesLEAllies': return foe <= own;
    case 'enemiesLTAllies': return foe < own;
    case 'enemiesGEAllies': return foe >= own;
    case 'enemiesGTAllies': return foe > own;
    case 'handCountLE': return state.players[me].hand.length <= (cond.n === undefined ? 7 : cond.n);
    /** 「若回合数 ≥ N」（精通技能「热寂 / 奥义」，作者 2026-10-24） */
    case 'turnAtLeast': return state.turn >= (cond.n === undefined ? 1 : cond.n);
    /** 「若友方国王生命 ≤ N」（精通技能「无尽」） */
    case 'ownKingHpAtMost': return state.players[me].kingHp <= (cond.n === undefined ? 1 : cond.n);
    default: throw new Error(`未知的 conditional 条件: ${JSON.stringify(cond)}`);
  }
}

/**
 * 召唤物的数值修正里，**动态字段**在这里解析。
 *
 * 目前只有 `costDelta` 可能是表达式：僵尸「其花费增加1」要写成
 *   modify: { costDelta: { sourceCostDelta: true, plus: 1 } }
 * 意思是「这张牌上一代被加了多少费，再加 1」—— 于是 5→6→7→8 逐代累加
 * （作者 2026-09 裁决）。`summon`（到场上）不用这个，因为它没有费用。
 */
function resolveSummonModify(state, ctx, modify) {
  if (!modify) return null;
  if (modify.costDelta === undefined || modify.costDelta === null) return modify;
  if (typeof modify.costDelta === 'number') return modify;
  return { ...modify, costDelta: resolveAmount(state, ctx, modify.costDelta) };
}
