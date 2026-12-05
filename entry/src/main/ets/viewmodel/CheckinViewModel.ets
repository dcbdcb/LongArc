/**
 * P6 晚间闭环 ViewModel
 *
 * 对应 PRD FR-4 / 17.4：晚间四问 → 本地诊断 + 明日微调 → 用户确认生效。
 * 对应详细设计 4.2 CheckinService.submit 的五步编排：
 *   1. 落库闭环记录（本地事实源）
 *   2. 卡点归类（纯规则）
 *   3. 策略库优先取本地映射；没有再走 AI —— 本步 AI 搁置，纯本地
 *   4. 依据晚间信号生成明日调整
 *   5. 用户确认后写回 applied 标记
 *
 * 降级原则：AI 不可用不返回错误，用本地文案兜底；只有第 1 步本地写库失败才算失败。
 * 本步没有 AI，所以整条链路每一步都能真机验证。
 *
 * 分层依赖：pages/Checkin → CheckinViewModel → LongArcRepository → model
 */

import { common } from '@kit.AbilityKit';
import { Goal, GoalStatus } from '../model/Goal';
import { todayString } from '../model/SeedData';
import {
  BlockerInput, Checkin, ClassifiedBlocker, PlanAdjustment, Strategy,
  encodeGoalIds, encodeBlockers, decodeGoalIds, decodeBlockers, blockerName
} from '../model/Checkin';
import {
  classifyBlockers, strategyFor, buildCoachText, buildTomorrowAdjustments, tomorrowString
} from '../model/CoachRules';
import { LongArcRepository } from '../data/LongArcRepository';

/** 页面四问的输入 */
export interface CheckinFormInput {
  date: string;
  completedGoalIds: string[];
  blockers: BlockerInput[];
  energy: number;
  mood: number;
  note: string;
}

/** 一条卡点 + 它的策略（页面展示用） */
export interface BlockerAdvice {
  goalName: string;
  typeLabel: string;
  note: string;
  strategies: Strategy[];
}

/** 提交结果：页面一屏内展示，不跳页 */
export interface CheckinResult {
  coachText: string;
  advice: BlockerAdvice[];
  adjustments: PlanAdjustment[];
  applied: boolean;
}

/** 空结果对象：给 @State 初始化，避开联合类型收窄问题 */
export function emptyCheckinResult(): CheckinResult {
  return { coachText: '', advice: [], adjustments: [], applied: false };
}

export class CheckinViewModel {
  goals: Goal[] = [];
  today: string = todayString();
  tomorrow: string = '';

  /** 今天是否已有闭环：页面据此显示"填写表单"还是"已有记录" */
  hasCheckin: boolean = false;
  checkin: Checkin | undefined = undefined;

  private repository: LongArcRepository = new LongArcRepository();

  /** 加载：打开库 → 读战线 → 读今日闭环 → 读已生效的明日调整 */
  async load(context: common.UIAbilityContext): Promise<void> {
    await this.repository.init(context);
    this.today = todayString();
    this.tomorrow = tomorrowString(this.today);
    this.goals = await this.repository.loadGoals();
    this.checkin = await this.repository.loadCheckinByDate(this.today);
    this.hasCheckin = this.checkin !== undefined;
  }

  /**
   * 从已有闭环恢复出表单输入（重进页面时能回显昨天填过什么）。
   * 没有闭环时返回 null，页面用默认空表单。
   */
  restoreInput(): CheckinFormInput | null {
    if (this.checkin === undefined) {
      return null;
    }
    const c: Checkin = this.checkin;
    return {
      date: c.date,
      completedGoalIds: decodeGoalIds(c.completedGoalIds),
      blockers: decodeBlockers(c.blockers),
      energy: c.energy,
      mood: c.mood,
      note: c.note
    };
  }

  /** 已生效的调整（杀进程重进后仍能显示"明日已调整"） */
  async loadApplied(): Promise<PlanAdjustment[]> {
    return await this.repository.loadAppliedAdjustments(this.tomorrow);
  }

  /**
   * 读今日已完成的战线 id。
   * 首次闭环时用它预勾选，用户就不用在晚间再点一遍白天已经做过的事。
   * 这是"一键完成"原则的延伸：能自动带出的就不要让用户重复输入。
   */
  async loadTodayCompletedIds(): Promise<string[]> {
    const tasks = await this.repository.loadTasks(this.today);
    const ids: string[] = [];
    for (const task of tasks) {
      if (task.completedAt > 0 && ids.indexOf(task.goalId) < 0) {
        ids.push(task.goalId);
      }
    }
    return ids;
  }

  /**
   * 提交闭环：五步编排的本地版。
   *
   * 注意顺序：先落库再算建议。这样即使后面的规则算出空结果，
   * 用户填的闭环记录也不会丢——"本地事实源"优先。
   */
  async submit(context: common.UIAbilityContext, input: CheckinFormInput): Promise<CheckinResult> {
    await this.repository.init(context);

    // ── 1. 落库闭环记录 ───────────────────────────────
    const now: number = Date.now();
    const checkinId: string = `checkin-${input.date}`;   // 一天一份，ID 稳定
    const record: Checkin = {
      checkinId: checkinId,
      date: input.date,
      completedGoalIds: encodeGoalIds(input.completedGoalIds),
      blockers: encodeBlockers(input.blockers),
      energy: input.energy,
      mood: input.mood,
      note: input.note,
      aiResponseId: '',   // AI 搁置：留空，接真 AI 后填 ID 以便可追溯
      updatedAt: now
    };
    await this.repository.saveCheckin(record);
    this.checkin = record;
    this.hasCheckin = true;

    // ── 2. 卡点归类（纯规则，用户已选类型优先）─────────
    const classified: ClassifiedBlocker[] = classifyBlockers(input.blockers);

    // ── 3. 策略库映射 + 本地兜底文案 ───────────────────
    const advice: BlockerAdvice[] = [];
    for (const item of classified) {
      const goal: Goal | undefined =
        this.goals.find((g: Goal) => g.goalId === item.goalId);
      advice.push({
        goalName: goal === undefined ? '未关联战线' : goal.name,
        typeLabel: blockerName(item.type),
        note: item.note,
        strategies: strategyFor(item.type)
      });
    }
    const coachText: string = buildCoachText(
      input.completedGoalIds.length,
      this.activeGoalCount(),
      input.energy,
      input.mood,
      classified
    );

    // ── 4. 生成明日调整建议（只建议，不直接改任务）───────
    const tomorrow: string = tomorrowString(input.date);
    const todayTasks = await this.repository.loadTasks(input.date);
    const adjustments: PlanAdjustment[] = buildTomorrowAdjustments(
      this.goals, todayTasks, tomorrow, input.energy
    );

    return { coachText: coachText, advice: advice, adjustments: adjustments, applied: false };
  }

  /**
   * 确认生效：把用户点头的调整标记 applied=1。
   *
   * 为什么不在 submit 里直接 applied=true：
   * PRD 17.4 明确"用户确认或忽略调整 → 卡片明日生效"，
   * 自动改动必须可追溯、可撤销（详细设计不变量 3）。
   * 两步提交把"建议"和"生效"分开，才有讨论的余地。
   */
  async applyAdjustments(
    context: common.UIAbilityContext,
    adjustments: PlanAdjustment[]
  ): Promise<void> {
    await this.repository.init(context);
    for (const item of adjustments) {
      const confirmed: PlanAdjustment = {
        adjustmentId: item.adjustmentId,
        date: item.date,
        goalId: item.goalId,
        reason: item.reason,
        fromLevel: item.fromLevel,
        toLevel: item.toLevel,
        applied: true,
        createdAt: item.createdAt
      };
      await this.repository.saveAdjustment(confirmed);
    }
  }

  /** 参与今日排程的战线数（只数 ACTIVE） */
  private activeGoalCount(): number {
    let count: number = 0;
    for (const goal of this.goals) {
      if (goal.status === GoalStatus.ACTIVE) {
        count++;
      }
    }
    return count;
  }
}
