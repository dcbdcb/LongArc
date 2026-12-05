/**
 * P1 今日驾驶舱 视图模型
 *
 * 对应详细设计 2.1「每个页面一个 VM，只持有状态 + 调服务」。
 * 本步骤已接入 RDB：VM 不再自己造种子数据，改为调用 LongArcRepository。
 * VM 的职责：把仓储返回的领域对象适配成页面好用的形状，并驱动界面刷新。
 *
 * 设计要点（ArkUI 状态管理）：
 * 页面用 @State 持有数组。如果只改数组里某一项的字段（tasks[0].actualValue = 10），
 * @State 无法感知这种深层修改，界面不会刷新。
 * 因此这里的方法都返回「新数组」，由页面整体赋值，确保 UI 即时更新。
 *
 * 为什么把 async 放在 VM 而不是页面：
 * 数据库读写是异步的，页面只负责「调方法 + 拿结果刷新」，
 * 不关心数据来自内存还是磁盘——这就是分层带来的好处。
 */

import { common } from '@kit.AbilityKit';
import { Goal, GoalType, GoalStatus, DailyTask, taskLevelName, goalTypeName } from '../model/Goal';
import { todayString } from '../model/SeedData';
import { LongArcRepository } from '../data/LongArcRepository';

/**
 * 驾驶舱卡片：把 Goal + DailyTask 合并成 UI 需要的数据
 */
export interface DashboardCard {
  goal: Goal;
  task: DailyTask;
  typeLabel: string;
  levelLabel: string;
  themeColor: string;
}

export class DashboardViewModel {
  goals: Goal[] = [];
  tasks: DailyTask[] = [];
  today: string = todayString();

  /** 仓储实例：VM 持有它，但不暴露给页面 */
  private repository: LongArcRepository = new LongArcRepository();

  /** 标记是否已加载，避免页面重复初始化 */
  private loaded: boolean = false;

  /**
   * 异步加载数据
   *
   * 流程：打开数据库 → 建表 → 首次装种子 → 补齐今日任务 → 读出 goals/tasks。
   * 全部 await 完成后返回，页面据此关闭加载态。
   */
  async load(context: common.UIAbilityContext): Promise<void> {
    if (this.loaded) {
      return;
    }
    await this.repository.init(context);
    this.today = todayString();
    await this.repository.ensureTasksForDate(this.today);
    this.goals = await this.repository.loadGoals();
    this.tasks = await this.repository.loadTasks(this.today);
    this.loaded = true;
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
   * 一键完成（FR-3.1）——异步版
   *
   * 先算新数组并更新内存，再把变化的 task 和 goal 写回数据库。
   * 顺序很重要：先内存后落库，界面可以立刻响应；落库失败时页面会提示。
   */
  async completeTask(taskId: string): Promise<DailyTask[]> {
    const now: number = Date.now();
    const target: DailyTask | undefined = this.tasks.find((t: DailyTask) => t.taskId === taskId);
    if (target === undefined) {
      return this.tasks;
    }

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

    // 已完成的重复点击不重复累加 streak
    if (target.completedAt === 0) {
      const goals: Goal[] = this.goals.map((g: Goal): Goal => {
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
      this.goals = goals;

      const changedGoal: Goal | undefined = goals.find((g: Goal) => g.goalId === target.goalId);
      if (changedGoal !== undefined) {
        await this.repository.saveGoal(changedGoal);
      }
    }

    this.tasks = newTasks;
    const changedTask: DailyTask | undefined =
      newTasks.find((t: DailyTask) => t.taskId === taskId);
    if (changedTask !== undefined) {
      await this.repository.saveTask(changedTask);
    }
    return newTasks;
  }

  /**
   * 撤销完成——异步版
   * 同步回退 streak（减到 0 为止），保证数据库与内存一致。
   */
  async undoTask(taskId: string): Promise<DailyTask[]> {
    const now: number = Date.now();
    const target: DailyTask | undefined = this.tasks.find((t: DailyTask) => t.taskId === taskId);
    if (target === undefined) {
      return this.tasks;
    }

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

    if (target.completedAt > 0) {
      const goals: Goal[] = this.goals.map((g: Goal): Goal => {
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
          streak: g.streak > 0 ? g.streak - 1 : 0,
          lastCompletedDate: '',
          updatedAt: now
        };
      });
      this.goals = goals;

      const changedGoal: Goal | undefined = goals.find((g: Goal) => g.goalId === target.goalId);
      if (changedGoal !== undefined) {
        await this.repository.saveGoal(changedGoal);
      }
    }

    this.tasks = newTasks;
    const changedTask: DailyTask | undefined =
      newTasks.find((t: DailyTask) => t.taskId === taskId);
    if (changedTask !== undefined) {
      await this.repository.saveTask(changedTask);
    }
    return newTasks;
  }

  /** 完成进度：已完成数 / 总数 */
  progress(): number {
    if (this.tasks.length === 0) {
      return 0;
    }
    return this.completedCount() / this.tasks.length;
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

  /** 四种战线的主题色 */
  themeColor(type: GoalType): string {
    switch (type) {
      case GoalType.DEADLINE:
        return '#D94841';
      case GoalType.DAILY_RIGID:
        return '#2E7D5B';
      case GoalType.PROJECT:
        return '#2B6CB0';
      case GoalType.MEMORY:
        return '#8B5E3C';
      default:
        return '#64748B';
    }
  }
}
