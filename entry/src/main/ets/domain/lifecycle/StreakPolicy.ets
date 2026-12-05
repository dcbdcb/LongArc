/**
 * 连续天数策略（详细设计 6.3 StreakPolicy）
 *
 * 这是对第 1~5 步遗留问题 P-02 的修正：原来点一次完成就 `streak + 1`，
 * 于是"连续 30 天"其实等于"累计完成 30 次"，隔一周再来得 31，断签也不归零。
 *
 * 三条规则：
 * 1. 暂停冻结：PAUSED 期间不改 streak（PRD 8.1「暂停时连续天数冻结」）
 * 2. 幂等：同一天重复完成不重复加（卡片误触、撤销后再点）
 * 3. 断签归零：上次完成不是昨天 → 从 1 重新开始
 *
 * 惰性求值（effectiveStreak）：
 * 不能依赖"每天零点结算"——用户连续几天不打开 App 时，那段代码根本不会执行。
 * 所以展示时现算：上次完成距今天 >1 天就是 0。
 */

import { Goal, GoalStatus } from '../../model/Goal';
import { daysBetween } from '../../model/DateUtil';

/** 一次完成/撤销之后，战线上的连续天数相关字段 */
export interface StreakResult {
  streak: number;
  lastCompletedDate: string;
}

/**
 * 完成一条任务后的连续天数。
 *
 * @param goal 完成前的战线
 * @param date 完成日期 yyyy-MM-dd（必须是任务所在日期，不是"现在"）
 */
export function onTaskCompleted(goal: Goal, date: string): StreakResult {
  // 规则 1：暂停期间冻结
  if (goal.status === GoalStatus.PAUSED) {
    return { streak: goal.streak, lastCompletedDate: goal.lastCompletedDate };
  }
  // 规则 2：同一天重复完成，原样返回
  if (goal.lastCompletedDate === date) {
    return { streak: goal.streak, lastCompletedDate: goal.lastCompletedDate };
  }
  // 规则 3：昨天完成过就 +1，否则从 1 开始
  if (goal.lastCompletedDate.length > 0 && daysBetween(goal.lastCompletedDate, date) === 1) {
    return { streak: goal.streak + 1, lastCompletedDate: date };
  }
  return { streak: 1, lastCompletedDate: date };
}

/**
 * 撤销完成后的连续天数。
 *
 * 已知取舍：撤销后无法还原"上一次完成是哪天"，所以把 lastCompletedDate 清空、
 * streak 退一位。这与详细设计 16.3「completedAt 单调」有冲突——那条规则是给
 * 分布式同步解冲突用的（第 20 步才会真正生效）。到那一步的正确做法是给撤销
 * 留一条"撤销事件"记录，而不是改写历史行，届时这里会跟着改。
 */
export function onTaskUndone(goal: Goal, date: string): StreakResult {
  if (goal.lastCompletedDate !== date) {
    return { streak: goal.streak, lastCompletedDate: goal.lastCompletedDate };
  }
  return {
    streak: goal.streak > 0 ? goal.streak - 1 : 0,
    lastCompletedDate: ''
  };
}

/**
 * 展示用的有效连续天数（惰性求值）。
 * PAUSED → 冻结原值；从未完成 → 0；gap ≤ 1 天 → 原值；gap ≥ 2 天 → 断签 0。
 */
export function effectiveStreak(goal: Goal, today: string): number {
  if (goal.status === GoalStatus.PAUSED) {
    return goal.streak;
  }
  if (goal.lastCompletedDate.length === 0) {
    return 0;
  }
  const gap: number = daysBetween(goal.lastCompletedDate, today);
  if (gap <= 1) {
    return goal.streak;
  }
  return 0;
}
