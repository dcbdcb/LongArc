/**
 * 初始种子数据
 *
 * 对应 PRD FR-1.1「初始四线建档」：
 * 用户明年有四项长期事项——学习 AI、学习中医、准备法考、解决上交叉综合症。
 *
 * 第 6 步的变化（重要）：
 * - **删掉了 createSeedTasks()**。以前每日任务由这段常量决定，导致新增战线永远
 *   不参与排程（评审断点 A）。现在任务由 domain/schedule/ScheduleEngine 按战线
 *   档案推导，这里只负责"第一次安装时四条线长什么样"。
 * - 四线补齐排程需要的字段：baseAction（动作模板）、deadline、priority、
 *   weeklyFrequency。没有它们，策略算不出"今天该做多少"。
 */

import { Goal, GoalType, GoalStatus } from './Goal';
import { dateToTimestamp } from './DateUtil';

/**
 * 法考客观题日期（PRD 第 14 节开放问题 1：默认按 9 月倒排，做成可配置参数）。
 * 第 6 步先写成常量，第 9 步设置页上线后改为用户可改。
 */
export const LAW_EXAM_DATE: string = '2027-09-12';

/**
 * 四条初始战线
 *
 * priority 1 最高：法考有硬截止排第一，康复每日刚性排第二，
 * 学习 AI 与中医属于长期复利，排后面（容量不够时先降它们）。
 */
export function createSeedGoals(): Goal[] {
  const now: number = Date.now();
  const goals: Goal[] = [
    {
      goalId: 'goal-law',
      name: '法考',
      type: GoalType.DEADLINE,
      status: GoalStatus.ACTIVE,
      weeklyBudgetHours: 12,
      dailyMinMinutes: 30,
      baseAction: '刑法真题',
      deadline: dateToTimestamp(LAW_EXAM_DATE),
      priority: 1,
      weeklyFrequency: 7,
      streak: 0,
      lastCompletedDate: '',
      updatedAt: now
    },
    {
      goalId: 'goal-rehab',
      name: '体态康复',
      type: GoalType.DAILY_RIGID,
      status: GoalStatus.ACTIVE,
      weeklyBudgetHours: 4,
      dailyMinMinutes: 10,
      baseAction: '胸椎伸展 + 肩胛后缩各 2 组',
      deadline: 0,
      priority: 2,
      weeklyFrequency: 7,
      streak: 0,
      lastCompletedDate: '',
      updatedAt: now
    },
    {
      goalId: 'goal-ai',
      name: '学习 AI',
      type: GoalType.PROJECT,
      status: GoalStatus.ACTIVE,
      weeklyBudgetHours: 8,
      dailyMinMinutes: 30,
      baseAction: '推进一个可运行的小增量',
      deadline: 0,
      priority: 3,
      weeklyFrequency: 5,
      streak: 0,
      lastCompletedDate: '',
      updatedAt: now
    },
    {
      goalId: 'goal-tcm',
      name: '学习中医',
      type: GoalType.MEMORY,
      status: GoalStatus.ACTIVE,
      weeklyBudgetHours: 5,
      dailyMinMinutes: 20,
      baseAction: '诵读经典',
      deadline: 0,
      priority: 4,
      weeklyFrequency: 5,
      streak: 0,
      lastCompletedDate: '',
      updatedAt: now
    }
  ];
  return goals;
}
