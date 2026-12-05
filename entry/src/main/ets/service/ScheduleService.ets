/**
 * 排程服务（用例编排）
 *
 * 为什么现在就有"服务层"：
 * 第 6 步之前，VM 直接调仓储，仓储里塞了"造任务"的业务逻辑（createSeedTasks），
 * 这就是评审里说的断点 A/C 的温床。真正的分工应该是：
 *
 *   VM（页面状态） → Service（用例编排：读信号 → 调领域引擎 → 落库） → Repository（只做 CRUD）
 *
 * 详细设计第 10 步规划的是完整的 ServiceContainer + Result<T> 错误通道，
 * 这里先落第一个服务，把"编排"这件事的位置定下来；第 10 步再统一包 Result。
 *
 * 本文件负责三件事：
 * 1. ensurePlan(date)：算信号 → 调 ScheduleEngine → 与库中已有任务合并落库
 * 2. setLevel(taskId, level)：用户手动切档，写回 source=MANUAL
 * 3. buildSignals(date)：昨日完成率、连续未完成天数、最近精力
 */

import { common } from '@kit.AbilityKit';
import { DailyTask, Goal, GoalStatus, TaskLevel, TaskSource, taskFromPlan, taskWithLevel } from '../model/Goal';
import { DailyPlan, ScheduleSignals } from '../model/Plan';
import { DEFAULT_WEEKLY_BUDGET_HOURS } from '../model/Capacity';
import { shiftDate } from '../model/DateUtil';
import { LongArcRepository } from '../data/LongArcRepository';
import { ScheduleEngine } from '../domain/schedule/ScheduleEngine';
import { planForLevel, LevelPlan } from '../domain/schedule/LevelPolicy';

/** 连续未完成最多往回看几天（避免用户几个月没打开时扫全表） */
const LOOKBACK_DAYS: number = 7;

export class ScheduleService {
  private repository: LongArcRepository;
  private engine: ScheduleEngine = new ScheduleEngine();

  /** 构造注入：仓储由调用方传入，服务自己不 new（可测试性的第一步） */
  constructor(repository: LongArcRepository) {
    this.repository = repository;
  }

  /**
   * 确保某一天的任务已按当前战线档案生成，并返回可直接展示的任务列表。
   *
   * 幂等：多次调用不会产生重复行。合并规则见 mergeAndPersist。
   */
  async ensurePlan(context: common.UIAbilityContext, date: string): Promise<DailyPlan> {
    await this.repository.init(context);
    const goals: Goal[] = await this.repository.loadGoals();
    const signals: ScheduleSignals = await this.buildSignals(date);

    const plan: DailyPlan = this.engine.generateDay({
      date: date,
      goals: goals,
      signals: signals,
      budgetHours: DEFAULT_WEEKLY_BUDGET_HOURS
    });

    const existing: DailyTask[] = await this.repository.loadTasks(date);
    const merged: DailyTask[] = await this.mergeAndPersist(plan.tasks, existing);

    return {
      date: plan.date,
      tasks: merged,
      capacity: plan.capacity,
      note: this.buildNote(plan.note, signals)
    };
  }

  /**
   * 用户手动切档（保底/标准/冲刺）。
   *
   * 关键点：切完把 source 标成 MANUAL。这样下次 ensurePlan 重新排程时不会把它
   * 覆盖回 AI 推荐的档位——"尊重用户当下的选择"比"算法更聪明"重要。
   *
   * 已完成的任务不允许改档（改了 targetValue 会让 100% 变成 80%，语义混乱）。
   */
  async setLevel(date: string, taskId: string, level: TaskLevel): Promise<DailyTask[]> {
    const goals: Goal[] = await this.repository.loadGoals();
    const tasks: DailyTask[] = await this.repository.loadTasks(date);

    const target: DailyTask | undefined = tasks.find((t: DailyTask) => t.taskId === taskId);
    if (target === undefined || target.completedAt > 0) {
      return tasks;
    }
    const goal: Goal | undefined = goals.find((g: Goal) => g.goalId === target.goalId);
    if (goal === undefined) {
      return tasks;
    }

    // 用保底量 × 新档位倍率重算，而不是在当前值上再乘（避免反复切档越乘越大）
    const plan: LevelPlan = planForLevel(goal, target.baseTarget, goal.dailyMinMinutes, level);
    const updated: DailyTask = taskWithLevel(
      target, level, plan.targetValue, plan.estimatedMinutes, TaskSource.MANUAL, Date.now()
    );
    await this.repository.saveTask(updated);

    const result: DailyTask[] = [];
    for (const task of tasks) {
      result.push(task.taskId === taskId ? updated : task);
    }
    return result;
  }

  /**
   * 合并落库：把引擎算出的计划写进库里，同时保护两类已有行
   *
   * 1. 已完成的行（completedAt > 0）：不许动 —— 这是历史记录
   * 2. 用户手动调过档的行（source = MANUAL）：不许动 —— 这是用户选择
   *
   * 匹配用 goalId + date 而不是 taskId：
   * v0 版本的任务 id 形如 `task-law-2026-12-05`，v1 是 `task-goal-law-2026-12-05`，
   * 只按 taskId 匹配会把老库里的同一件事当成两件，插出重复行。
   */
  private async mergeAndPersist(
    planned: DailyTask[],
    existing: DailyTask[]
  ): Promise<DailyTask[]> {
    const now: number = Date.now();
    const result: DailyTask[] = [];

    for (const plan of planned) {
      const current: DailyTask | undefined = existing.find(
        (t: DailyTask) => t.goalId === plan.goalId && t.date === plan.date
      );
      if (current === undefined) {
        await this.repository.saveTask(plan);
        result.push(plan);
        continue;
      }
      if (current.completedAt > 0 || current.source === TaskSource.MANUAL) {
        result.push(current);
        continue;
      }
      // 算出来和库里一致就不写：避免每次打开 App 都白写 4 行、把 version 越推越大
      if (this.samePlan(current, plan)) {
        result.push(current);
        continue;
      }
      const refreshed: DailyTask = taskFromPlan(current, plan, now);
      await this.repository.saveTask(refreshed);
      result.push(refreshed);
    }
    return result;
  }

  /** 计划字段是否与库中一致（不含 actualValue/completedAt/version） */
  private samePlan(current: DailyTask, plan: DailyTask): boolean {
    return current.level === plan.level
      && current.action === plan.action
      && current.baseTarget === plan.baseTarget
      && current.targetValue === plan.targetValue
      && current.unit === plan.unit
      && current.estimatedMinutes === plan.estimatedMinutes;
  }

  /**
   * 排程信号（详细设计 3.2 DailySignals）
   *
   * 睡眠与日历空闲需要授权（第 19、20 步才接），这里固定 -1 表示"没有数据"，
   * 引擎会跳过对应分支，不会误判成"睡了 0 小时"。
   */
  private async buildSignals(date: string): Promise<ScheduleSignals> {
    const yesterday: string = shiftDate(date, -1);
    const yesterdayTasks: DailyTask[] = await this.repository.loadTasks(yesterday);

    let rate: number = 1;   // 昨天没有任务（比如刚安装）视为不惩罚
    if (yesterdayTasks.length > 0) {
      let done: number = 0;
      for (const task of yesterdayTasks) {
        if (task.completedAt > 0) {
          done++;
        }
      }
      rate = done / yesterdayTasks.length;
    }

    // 连续未完成：从昨天往回数，遇到"全部完成"或"没有任务记录"就停
    let missed: number = 0;
    let cursor: string = yesterday;
    for (let i: number = 0; i < LOOKBACK_DAYS; i++) {
      const tasks: DailyTask[] = await this.repository.loadTasks(cursor);
      if (tasks.length === 0) {
        break;
      }
      const allDone: boolean = tasks.every((t: DailyTask) => t.completedAt > 0);
      if (allDone) {
        break;
      }
      missed++;
      cursor = shiftDate(cursor, -1);
    }

    const energy: number = await this.repository.loadLatestEnergy();
    return {
      date: date,
      yesterdayCompletionRate: rate,
      consecutiveMissed: missed,
      energy: energy,
      sleepHours: -1,
      freeMinutes: -1
    };
  }

  /** 提示文案：容量超载优先，其次连续未完成（PRD 17.6 降级提示的措辞） */
  private buildNote(engineNote: string, signals: ScheduleSignals): string {
    if (engineNote.length > 0) {
      return engineNote;
    }
    if (signals.consecutiveMissed >= 1) {
      return `连续 ${signals.consecutiveMissed} 天没完成，今天先做保底版，不追加新内容。`;
    }
    return '';
  }

  /** 供页面判断"这条线今天是否参与排程"（观察/暂停/归档不参与） */
  static isScheduled(goal: Goal): boolean {
    return goal.status === GoalStatus.ACTIVE;
  }
}
