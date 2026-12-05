/**
 * P1 今日驾驶舱 视图模型
 *
 * 对应详细设计 2.1「每个页面一个 VM，只持有状态 + 调服务」。
 *
 * 第 6 步的变化（把评审里的三个问题一起修掉）：
 * 1. 任务不再由仓储"造"，而是 ScheduleService 调排程引擎生成（修断点 A）
 * 2. 进度口径统一为"参与今日排程的任务数"，与卡片数一致（修 P-01）
 * 3. 连续天数交给 StreakPolicy，断签归零、同日重复完成不累加（修 P-02）
 *
 * 设计要点（ArkUI 状态管理，沿用前几步的经验）：
 * 页面用 @State 持有数组。只改数组里某一项的字段，@State 感知不到，
 * 所以这里的方法都返回「新数组」，由页面整体赋值。
 */

import { common } from '@kit.AbilityKit';
import {
  Goal, GoalType, GoalStatus, DailyTask, TaskLevel, goalTypeName,
  taskWithProgress, withStreak
} from '../model/Goal';
import { todayString } from '../model/DateUtil';
import { DailyPlan } from '../model/Plan';
import { LongArcRepository } from '../data/LongArcRepository';
import { ScheduleService } from '../service/ScheduleService';
import { effectiveStreak, onTaskCompleted, onTaskUndone, StreakResult } from '../domain/lifecycle/StreakPolicy';

/**
 * 驾驶舱卡片：把 Goal + DailyTask 合并成 UI 需要的数据
 */
export interface DashboardCard {
  goal: Goal;
  task: DailyTask;
  typeLabel: string;
  themeColor: string;
  streakDays: number;        // 有效连续天数（断签显示 0）
  estimatedMinutes: number;  // 当前档位预计时长
  canAdjust: boolean;        // 未完成时才允许切档
}

export class DashboardViewModel {
  goals: Goal[] = [];
  tasks: DailyTask[] = [];
  today: string = todayString();
  /** 今日提示（超预算 / 连续未完成降档），空串表示无 */
  note: string = '';

  private repository: LongArcRepository;
  private service: ScheduleService;

  /** 标记是否已加载，避免页面重复初始化 */
  private loaded: boolean = false;

  /**
   * 显式构造函数而不是字段初始化里互相引用：
   * service 依赖 repository，用构造函数把顺序写清楚，也顺便演示"依赖注入"——
   * 将来第 10 步换成 ServiceContainer 提供实例时，只改这一行。
   */
  constructor() {
    this.repository = new LongArcRepository();
    this.service = new ScheduleService(this.repository);
  }

  /**
   * 异步加载数据
   *
   * 流程：打开数据库（含迁移）→ 排程服务生成今日计划 → 读出战线与任务。
   */
  async load(context: common.UIAbilityContext): Promise<void> {
    if (this.loaded) {
      return;
    }
    this.today = todayString();
    const plan: DailyPlan = await this.service.ensurePlan(context, this.today);
    this.goals = await this.repository.loadGoals();
    this.tasks = plan.tasks;
    this.note = plan.note;
    this.loaded = true;
  }

  /**
   * 组装页面需要的卡片数据
   * 任务列表本身只含 ACTIVE 战线（引擎已过滤），这里保留过滤作为二次防线。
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
        themeColor: this.themeColor(goal.type),
        streakDays: effectiveStreak(goal, this.today),
        estimatedMinutes: task.estimatedMinutes,
        canAdjust: task.completedAt === 0
      });
    }
    return cards;
  }

  /**
   * 一键完成（FR-3.1）
   *
   * 顺序：先算新数组并更新内存（界面立刻响应），再把变化的 task 和 goal 写回数据库。
   * 重复点击已完成的卡片直接返回，不重复累加连续天数（幂等）。
   */
  async completeTask(taskId: string): Promise<DailyTask[]> {
    const now: number = Date.now();
    const target: DailyTask | undefined = this.tasks.find((t: DailyTask) => t.taskId === taskId);
    if (target === undefined || target.completedAt > 0) {
      return this.tasks;
    }

    this.tasks = this.replaceTask(taskWithProgress(target, target.targetValue, now, now));
    await this.repository.saveTask(this.findTask(taskId, this.tasks));

    const goal: Goal | undefined = this.goals.find((g: Goal) => g.goalId === target.goalId);
    if (goal !== undefined) {
      const result: StreakResult = onTaskCompleted(goal, this.today);
      await this.saveGoalStreak(goal, result, now);
    }
    return this.tasks;
  }

  /**
   * 撤销完成
   * 同步回退 streak（StreakPolicy.onTaskUndone 处理边界），保证数据库与内存一致。
   */
  async undoTask(taskId: string): Promise<DailyTask[]> {
    const now: number = Date.now();
    const target: DailyTask | undefined = this.tasks.find((t: DailyTask) => t.taskId === taskId);
    if (target === undefined || target.completedAt === 0) {
      return this.tasks;
    }

    this.tasks = this.replaceTask(taskWithProgress(target, 0, 0, now));
    await this.repository.saveTask(this.findTask(taskId, this.tasks));

    const goal: Goal | undefined = this.goals.find((g: Goal) => g.goalId === target.goalId);
    if (goal !== undefined) {
      const result: StreakResult = onTaskUndone(goal, this.today);
      await this.saveGoalStreak(goal, result, now);
    }
    return this.tasks;
  }

  /**
   * 切换档位（保底/标准/冲刺）
   *
   * 业务规则（倍率、最低量、PROJECT 的特殊处理）全在 domain/schedule/LevelPolicy，
   * 这里只负责"把用户点的东西交给服务、把结果同步到内存"。
   */
  async setLevel(taskId: string, level: TaskLevel): Promise<DailyTask[]> {
    this.tasks = await this.service.setLevel(this.today, taskId, level);
    return this.tasks;
  }

  /** 进度：已完成数 / 参与今日排程任务数（与卡片数严格一致） */
  progress(): number {
    const total: number = this.tasks.length;
    if (total === 0) {
      return 0;
    }
    return this.completedCount() / total;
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

  /** 返回一个把指定 task 换掉的新数组（@State 需要整体替换才能刷新） */
  private replaceTask(updated: DailyTask): DailyTask[] {
    const list: DailyTask[] = [];
    for (const task of this.tasks) {
      list.push(task.taskId === updated.taskId ? updated : task);
    }
    return list;
  }

  /** 从数组里取出指定 task（调用前保证存在，找不到时抛错暴露 bug，而不是静默写入脏数据） */
  private findTask(taskId: string, list: DailyTask[]): DailyTask {
    const found: DailyTask | undefined = list.find((t: DailyTask) => t.taskId === taskId);
    if (found === undefined) {
      throw new Error(`任务不存在：${taskId}`);
    }
    return found;
  }

  /** 落库新的连续天数，并同步内存中的 goals */
  private async saveGoalStreak(goal: Goal, result: StreakResult, now: number): Promise<void> {
    const updated: Goal = withStreak(goal, result.streak, result.lastCompletedDate, now);
    this.goals = this.goals.map((g: Goal): Goal => g.goalId === goal.goalId ? updated : g);
    await this.repository.saveGoal(updated);
  }
}
