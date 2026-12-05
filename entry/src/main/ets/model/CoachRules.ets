/**
 * 晚间闭环规则层（FR-4.2 / FR-4.3）
 *
 * 对应详细设计 6.8「卡点分类与策略映射」和 4.2「CheckinService.submit」。
 * 本文件是纯函数集合，零 @kit 依赖、零 IO：
 * - 输入什么就输出什么，可在 Node 下单测
 * - 接真 AI 时只替换 buildCoachText 一个函数，调用方不用动
 * - 这是"失败降级不阻断"的落点：AI 不可用时用本地文案顶上
 */

import {
  Blocker, BlockerInput, ClassifiedBlocker, Strategy, PlanAdjustment
} from './Checkin';
import { Goal, GoalType, DailyTask, TaskLevel } from './Goal';

/**
 * 卡点归类（详细设计 6.8）
 *
 * 用户已选类型优先；选了 NONE 时按备注关键词推断，优先级从高到低：
 * 身体 → 时间 → 概念 → 方法 → 其余归动力。
 *
 * 为什么用 indexOf 而不是正则：ArkTS 严格模式对正则字面量的支持在不同
 * SDK 版本有差异，字符串包含判断行为稳定，且这里的规则本来就只需子串匹配。
 */
export function classifyBlockers(items: BlockerInput[]): ClassifiedBlocker[] {
  const result: ClassifiedBlocker[] = [];
  for (const item of items) {
    let type: Blocker = item.type;
    if (type === Blocker.NONE) {
      const text: string = item.note;
      if (containsAny(text, ['疼', '不舒服', '拉伤', '眩晕', '生病'])) {
        type = Blocker.BODY;
      } else if (containsAny(text, ['没时间', '加班', '太忙', '来不及'])) {
        type = Blocker.TIME;
      } else if (containsAny(text, ['看不懂', '概念', '原理', '定义'])) {
        type = Blocker.CONCEPT;
      } else if (containsAny(text, ['做题慢', '方法', '套路', '不会做'])) {
        type = Blocker.METHOD;
      } else {
        type = Blocker.MOTIVATION;
      }
    }
    result.push({ goalId: item.goalId, type: type, note: item.note });
  }
  return result;
}

/** 字符串是否包含任一关键词 */
function containsAny(text: string, words: string[]): boolean {
  for (const word of words) {
    if (text.indexOf(word) >= 0) {
      return true;
    }
  }
  return false;
}

/**
 * 本地策略库（详细设计 6.8）
 * 每类至少 2 条可执行策略，禁止"加油""坚持住"这类空泛鼓励（PRD 10）。
 * 用函数返回数组而不是 Record<Blocker, Strategy[]>：
 * ArkTS 严格模式对以枚举为键的对象字面量支持不稳，switch 最保险。
 */
export function strategyFor(type: Blocker): Strategy[] {
  switch (type) {
    case Blocker.CONCEPT:
      return [
        { text: '换一本教材重读该概念，用自己的话复述 3 句', resourceKind: 'BOOK' },
        { text: '找 1 道基础题验证理解，错了就回到定义', resourceKind: 'EXERCISE' }
      ];
    case Blocker.METHOD:
      return [
        { text: '把错题按错因重做一遍，只做同类 5 题', resourceKind: 'EXERCISE' },
        { text: '找 1 个完整范例，逐步拆出解题套路', resourceKind: 'CASE' }
      ];
    case Blocker.MOTIVATION:
      return [
        { text: '把明天的动作缩到 5 分钟，先恢复节奏', resourceKind: 'STEP' },
        { text: '换个环境做，或约人一起做同一件小事', resourceKind: 'STEP' }
      ];
    case Blocker.TIME:
      return [
        { text: '把动作拆成 2 个 10 分钟，插进碎片时间', resourceKind: 'STEP' },
        { text: '砍掉一件低优先级的事，把时间留给这条线', resourceKind: 'STEP' }
      ];
    case Blocker.BODY:
      return [
        { text: '换成温和替代动作，保持不断签', resourceKind: 'REHAB' },
        { text: '今天休息，明天只做保底版', resourceKind: 'REST' }
      ];
    default:
      return [
        { text: '明天先做保底版，不追加新内容', resourceKind: 'STEP' },
        { text: '把卡点记下来，明天再决定怎么调整', resourceKind: 'NOTE' }
      ];
  }
}

/**
 * 本地教练文案（替代 AI 的降级实现）
 *
 * 文案原则（PRD 10 / 17.9）：
 * - 用行动语言，不用评判语言："明天先做保底版"，不写"你又没完成"
 * - 只跟用户自己的历史比，不排名不羞辱
 * - 一屏内能读完，所以最多三段
 *
 * 接真 AI 时：把这个函数换成 AI 网关调用，失败时回退到本函数即可。
 */
export function buildCoachText(
  completedCount: number,
  totalCount: number,
  energy: number,
  mood: number,
  blockers: ClassifiedBlocker[]
): string {
  const lines: string[] = [];

  if (totalCount > 0 && completedCount === totalCount) {
    lines.push('今天的动作都推进了，节奏保持住。');
  } else if (completedCount > 0) {
    lines.push(`今天推进了 ${completedCount} 条，先把没做的那条留到明天。`);
  } else {
    lines.push('今天没有推进也没关系，明天从最小动作重新开始。');
  }

  if (energy <= 2) {
    lines.push('精力偏低，明天各线只做保底版，不追加。');
  } else if (mood <= 2) {
    lines.push('状态一般，明天先做最短的那件小事。');
  }

  if (blockers.length > 0) {
    lines.push('卡点已经分好类，下面给了可以直接照做的办法。');
  }
  return lines.join('');
}

/** 降档函数：唯一实现，别处不许重复写（详细设计 6.1） */
export function downgrade(level: TaskLevel): TaskLevel {
  if (level === TaskLevel.SPRINT) {
    return TaskLevel.STANDARD;
  }
  if (level === TaskLevel.STANDARD) {
    return TaskLevel.MINIMUM;
  }
  return TaskLevel.MINIMUM;   // 保底档不再降，只降档不断签
}

/**
 * 生成明日调整建议（FR-4.4）
 *
 * 本步的简化规则：今日未完成的 ACTIVE 战线，明日降一档。
 * 精力 <= 2 时，学习类（DEADLINE / PROJECT / MEMORY）再降一档——
 * 但保底档是地板，不会降到不存在。
 *
 * 重要：这里只生成"建议"，不直接改明日的 DailyTask。
 * 用户点"确认生效"后，VM 才会应用并写库（PRD 17.4：用户确认或忽略调整）。
 * 这就是"AI 自动改动必须可追溯、可撤销"的落地。
 */
export function buildTomorrowAdjustments(
  goals: Goal[],
  todayTasks: DailyTask[],
  tomorrow: string,
  energy: number
): PlanAdjustment[] {
  const adjustments: PlanAdjustment[] = [];
  const now: number = Date.now();

  for (const task of todayTasks) {
    if (task.completedAt > 0) {
      continue;
    }
    const goal: Goal | undefined = goals.find((g: Goal) => g.goalId === task.goalId);
    if (goal === undefined || goal.status !== 'ACTIVE') {
      continue;
    }

    let toLevel: TaskLevel = downgrade(task.level);
    if (energy <= 2 && isLearning(goal.type) && toLevel === TaskLevel.STANDARD) {
      toLevel = downgrade(toLevel);
    }

    adjustments.push({
      adjustmentId: `adj-${goal.goalId}-${tomorrow}`,
      date: tomorrow,
      goalId: goal.goalId,
      reason: `${goal.name}：明天先做${levelText(toLevel)}版`,
      fromLevel: task.level.toString(),
      toLevel: toLevel.toString(),
      applied: false,
      createdAt: now
    });
  }
  return adjustments;
}

/** 学习类：精力低时优先降这些， Daily_Rigid 保持连续不断签 */
function isLearning(type: GoalType): boolean {
  return type === GoalType.DEADLINE || type === GoalType.PROJECT || type === GoalType.MEMORY;
}

/** 档位中文，用于拼 reason */
function levelText(level: TaskLevel): string {
  if (level === TaskLevel.MINIMUM) {
    return '保底';
  }
  if (level === TaskLevel.STANDARD) {
    return '标准';
  }
  return '冲刺';
}

/** 取明天的日期字符串 yyyy-MM-dd，不用 Date 的字符串本地化格式 */
export function tomorrowString(from: string): string {
  const parts: string[] = from.split('-');
  if (parts.length !== 3) {
    return from;
  }
  const year: number = Number.parseInt(parts[0]);
  const month: number = Number.parseInt(parts[1]);
  const day: number = Number.parseInt(parts[2]);
  if (!Number.isFinite(year) || !Number.isFinite(month) || !Number.isFinite(day)) {
    return from;
  }
  const d: Date = new Date(year, month - 1, day + 1);
  const mm: string = d.getMonth() + 1 < 10 ? `0${d.getMonth() + 1}` : `${d.getMonth() + 1}`;
  const dd: string = d.getDate() < 10 ? `0${d.getDate()}` : `${d.getDate()}`;
  return `${d.getFullYear()}-${mm}-${dd}`;
}
