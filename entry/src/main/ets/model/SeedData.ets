/**
 * 初始种子数据
 *
 * 对应 PRD FR-1.1「初始四线建档」：
 * 用户明年有四项长期事项——学习 AI、学习中医、准备法考、解决上交叉综合症。
 *
 * 本步骤先用代码内置的种子数据把界面跑通（可安装到手机验证），
 * 下一步再替换为「AI 引导访谈建档 + RDB 持久化」。
 * 这是增量开发常用的做法：先打通 UI 闭环，再替换数据源。
 */

import { Goal, GoalType, GoalStatus, DailyTask, TaskLevel } from './Goal';

/**
 * 取当天日期字符串 yyyy-MM-dd
 * 不使用任何 Kit，纯 Date API。
 */
export function todayString(): string {
  const d: Date = new Date();
  const y: number = d.getFullYear();
  const m: number = d.getMonth() + 1;
  const day: number = d.getDate();
  const mm: string = m < 10 ? `0${m}` : `${m}`;
  const dd: string = day < 10 ? `0${day}` : `${day}`;
  return `${y}-${mm}-${dd}`;
}

/**
 * 四条初始战线
 * deadline 日期按 PRD 14 节开放问题：法考默认按 9 月客观题倒排，做成可配置参数。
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
      streak: 0,
      lastCompletedDate: '',
      updatedAt: now
    }
  ];
  return goals;
}

/**
 * 四条战线今日的保底档任务（FR-2.2 每日三档任务）
 * 第一版只给出保底档，让驾驶舱能一键完成；标准/冲刺档在第二步排程引擎里补齐。
 */
export function createSeedTasks(date: string): DailyTask[] {
  const now: number = Date.now();
  const tasks: DailyTask[] = [
    {
      taskId: `task-law-${date}`,
      goalId: 'goal-law',
      date: date,
      level: TaskLevel.MINIMUM,
      action: '刑法真题 10 题',
      targetValue: 10,
      actualValue: 0,
      unit: '题',
      completedAt: 0,
      updatedAt: now
    },
    {
      taskId: `task-rehab-${date}`,
      goalId: 'goal-rehab',
      date: date,
      level: TaskLevel.MINIMUM,
      action: '胸椎伸展 + 肩胛后缩各 2 组',
      targetValue: 10,
      actualValue: 0,
      unit: '分钟',
      completedAt: 0,
      updatedAt: now
    },
    {
      taskId: `task-ai-${date}`,
      goalId: 'goal-ai',
      date: date,
      level: TaskLevel.MINIMUM,
      action: '推进一个可运行的小增量',
      targetValue: 1,
      actualValue: 0,
      unit: '个',
      completedAt: 0,
      updatedAt: now
    },
    {
      taskId: `task-tcm-${date}`,
      goalId: 'goal-tcm',
      date: date,
      level: TaskLevel.MINIMUM,
      action: '诵读经典 10 分钟',
      targetValue: 10,
      actualValue: 0,
      unit: '分钟',
      completedAt: 0,
      updatedAt: now
    }
  ];
  return tasks;
}
