/**
 * P1 今日驾驶舱 视图模型
 *
 * 对应详细设计 2.1「每个页面一个 VM，只持有状态 + 调服务」。
 * 本步骤还没有仓储和服务层，VM 直接操作内存数组；
 * 第三步接入 RDB 后，这里会改成调用 GoalService / TaskService。
 *
 * 设计要点（ArkUI 状态管理）：
 * 页面用 @State 持有数组。如果只改数组里某一项的字段（tasks[0].actualValue = 10），
 * @State 无法感知这种深层修改，界面不会刷新。
 * 因此这里的方法都返回「新数组」，由页面整体赋值，确保 UI 即时更新。
 * 这也和详细设计中「写操作产生新版本 + 可撤销」的思路一致。
 */

import { Goal, GoalType, GoalStatus, DailyTask, taskLevelName, goalTypeName } from '../model/Goal';
import { createSeedGoals, createSeedTasks, todayString } from '../model/SeedData';

/**
 * 驾驶舱卡片：把 Goal + DailyTask 合并成 UI 需要的数据
 * ViewModel 的职责就是把领域对象适配成页面好用的形状。
 */
export interface DashboardCard {
  goal: Goal;
  task: DailyTask;
  typeLabel: string;
  levelLabel: string;
  themeColor: string;
}

export class DashboardViewModel {
  goals: Goal[];
  tasks: DailyTask[];
  today: string;

  constructor() {
    this.today = todayString();
    this.goals = createSeedGoals();
    this.tasks = createSeedTasks(this.today);
  }

  /**
   * 组装页面需要的卡片数据
   * 只展示 ACTIVE 战线（FR-1.6：观察/暂停/归档不排入今日）
   */
  buildCards(): DashboardCard[] {
    const cards: DashboardCard[] = [];
    for (const task of this.tasks) {
      const goal: Goal | undefined = this.goals.find((g: Goal) => g.goalId === task.goalId);
      if (goal === undefined || goal.status !== GoalStatus.ACTIVE) {
        continue;
      }
      cards.push({
        goal: goal,
        task: task,
        typeLabel: goalTypeName(goal.type),
        levelLabel: taskLevelName(task.level),
        themeColor: this.themeColor(goal.type)
      });
    }
    return cards;
  }

  /**
   * 一键完成（FR-3.1）
   * 返回新的 tasks 数组，同时把战线连续天数 +1、写入上次完成日期。
   */
  completeTask(taskId: string): DailyTask[] {
    const now: number = Date.now();
    const newTasks: DailyTask[] = this.tasks.map((t: DailyTask): DailyTask => {
      if (t.taskId !== taskId) {
        return t;
      }
      return {
        taskId: t.taskId,
        goalId: t.goalId,
        date: t.date,
        level: t.level,
        action: t.action,
        targetValue: t.targetValue,
        actualValue: t.targetValue,
        unit: t.unit,
        completedAt: now,
        updatedAt: now
      };
    });

    // 同步更新战线的连续天数；已完成的重复点击不重复累加
    const target: DailyTask | undefined = this.tasks.find((t: DailyTask) => t.taskId === taskId);
    if (target !== undefined && target.completedAt === 0) {
      this.goals = this.goals.map((g: Goal): Goal => {
        if (g.goalId !== target.goalId) {
          return g;
        }
        return {
          goalId: g.goalId,
          name: g.name,
          type: g.type,
          status: g.status,
          weeklyBudgetHours: g.weeklyBudgetHours,
          dailyMinMinutes: g.dailyMinMinutes,
          streak: g.streak + 1,
          lastCompletedDate: this.today,
          updatedAt: now
        };
      });
    }

    this.tasks = newTasks;
    return newTasks;
  }

  /**
   * 撤销完成（为后续「AI 调整可一键撤销」打基础，本步先给卡片用）
   */
  undoTask(taskId: string): DailyTask[] {
    const now: number = Date.now();
    const newTasks: DailyTask[] = this.tasks.map((t: DailyTask): DailyTask => {
      if (t.taskId !== taskId) {
        return t;
      }
      return {
        taskId: t.taskId,
        goalId: t.goalId,
        date: t.date,
        level: t.level,
        action: t.action,
        targetValue: t.targetValue,
        actualValue: 0,
        unit: t.unit,
        completedAt: 0,
        updatedAt: now
      };
    });
    this.tasks = newTasks;
    return newTasks;
  }

  /**
   * 完成进度：已完成数 / 总数，用于顶部负荷条与进度环
   */
  progress(): number {
    if (this.tasks.length === 0) {
      return 0;
    }
    let done: number = 0;
    for (const t of this.tasks) {
      if (t.completedAt > 0) {
        done++;
      }
    }
    return done / this.tasks.length;
  }

  completedCount(): number {
    let done: number = 0;
    for (const t of this.tasks) {
      if (t.completedAt > 0) {
        done++;
      }
    }
    return done;
  }

  /**
   * 四种战线的主题色，集中在 VM 里，页面与组件不写死颜色。
   */
  themeColor(type: GoalType): string {
    switch (type) {
      case GoalType.DEADLINE:
        return '#D94841';  // 法考：暖红，紧迫感
      case GoalType.DAILY_RIGID:
        return '#2E7D5B';  // 康复：稳绿，健康
      case GoalType.PROJECT:
        return '#2B6CB0';  // AI：沉蓝，项目
      case GoalType.MEMORY:
        return '#8B5E3C';  // 中医：棕黄，积累
      default:
        return '#64748B';
    }
  }
}
