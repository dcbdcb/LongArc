/**
 * 晚间闭环领域模型（FR-4）
 *
 * 对应设计文档：
 * - PRD FR-4 每日闭环与 AI 教练
 * - 详细设计 3.1 枚举 Blocker、3.2 实体 Checkin / PlanAdjustment
 * - 详细设计 4.2 CheckinService.submit 的编排
 *
 * 这一层和 Goal.ets / Capacity.ets 一样，零 @kit 依赖：
 * 只描述"闭环记录是什么、卡点是什么、明日调整是什么"，不认识数据库和 UI。
 */

/**
 * 卡点类型（详细设计 3.1）
 * - NONE：用户没选，让规则从备注文字里推断
 * - CONCEPT：概念看不懂
 * - METHOD：方法/做题套路不会
 * - MOTIVATION：不想做、拖延
 * - TIME：没时间、加班
 * - BODY：身体不适
 */
export enum Blocker {
  NONE = 'NONE',
  CONCEPT = 'CONCEPT',
  METHOD = 'METHOD',
  MOTIVATION = 'MOTIVATION',
  TIME = 'TIME',
  BODY = 'BODY'
}

/** 卡点输入：用户选了类型，或只写了备注让规则推断 */
export interface BlockerInput {
  goalId: string;
  type: Blocker;
  note: string;
}

/** 归类后的卡点：type 一定不是 NONE */
export interface ClassifiedBlocker {
  goalId: string;
  type: Blocker;
  note: string;
}

/** 一条可执行策略（禁止空泛鼓励，见 PRD 10） */
export interface Strategy {
  text: string;
  resourceKind: string;
}

/** 闭环签到记录，字段与详细设计 7.2 Checkin 表一一对应 */
export interface Checkin {
  checkinId: string;
  date: string;
  completedGoalIds: string;   // JSON: string[]
  blockers: string;           // JSON: BlockerInput[]
  energy: number;             // 1~5
  mood: number;               // 1~5
  note: string;
  aiResponseId: string;       // 接真 AI 后填，本步留空串
  updatedAt: number;
}

/**
 * 明日计划调整记录（详细设计 7.2 PlanAdjustment）
 * 关键约束：AI/规则自动改动必须可追溯、可撤销（贯穿全文不变量 3），
 * 所以每一条调整都带 reason 和 applied 标记，不直接偷偷改任务。
 */
export interface PlanAdjustment {
  adjustmentId: string;
  date: string;               // 生效日期（明日）
  goalId: string;
  reason: string;
  fromLevel: string;
  toLevel: string;
  applied: boolean;           // 用户是否已确认生效
  createdAt: number;
}

/** 卡点类型中文文案，集中放模型层避免页面硬编码 */
export function blockerName(type: Blocker): string {
  switch (type) {
    case Blocker.CONCEPT:
      return '概念不懂';
    case Blocker.METHOD:
      return '方法不会';
    case Blocker.MOTIVATION:
      return '动力不足';
    case Blocker.TIME:
      return '时间不够';
    case Blocker.BODY:
      return '身体不适';
    default:
      return '未分类';
  }
}

/** 空闭环对象：给 @State 初始化用，避免联合类型在 ArkUI 里收窄失败 */
export function emptyCheckin(): Checkin {
  return {
    checkinId: '',
    date: '',
    completedGoalIds: '',
    blockers: '',
    energy: 3,
    mood: 3,
    note: '',
    aiResponseId: '',
    updatedAt: 0
  };
}

// ── 序列化工具 ────────────────────────────────────────────
// 设计文档里 completedGoalIds / blockers 存 JSON 字符串。
// 本步用简单的分隔符格式代替，理由：
// ArkTS 严格模式下 JSON.parse 返回 Object，转回具体类型需要 as 断言，
// 而 as 在本项目前几步已经踩过坑（见 02 问题记录）。
// 分隔符格式可读、可手改、零断言，教学阶段更稳。
// 将来接 AI / 分布式同步时换回 JSON，只需替换这四个函数，表和页面都不动。

/** id 列表 → "goal-law,goal-ai" */
export function encodeGoalIds(ids: string[]): string {
  return ids.join(',');
}

/** "goal-law,goal-ai" → id 列表 */
export function decodeGoalIds(text: string): string[] {
  if (text.length === 0) {
    return [];
  }
  return text.split(',');
}

/** 卡点列表 → "goalId|TYPE|note;goalId|TYPE|note" */
export function encodeBlockers(items: BlockerInput[]): string {
  const parts: string[] = [];
  for (const item of items) {
    // 用 split/join 替换分隔符，不用正则（与 CoachRules 同样的兼容考虑）
    const safeNote: string = item.note.split('|').join(' ').split(';').join(' ');
    parts.push(`${item.goalId}|${item.type.toString()}|${safeNote}`);
  }
  return parts.join(';');
}

/** 卡点字符串 → 列表；字符串转枚举用显式比较，不用 as */
export function decodeBlockers(text: string): BlockerInput[] {
  const result: BlockerInput[] = [];
  if (text.length === 0) {
    return result;
  }
  const parts: string[] = text.split(';');
  for (const part of parts) {
    const fields: string[] = part.split('|');
    if (fields.length < 2) {
      continue;
    }
    result.push({
      goalId: fields[0],
      type: toBlocker(fields[1]),
      note: fields.length >= 3 ? fields[2] : ''
    });
  }
  return result;
}

/** 字符串 → Blocker 枚举 */
export function toBlocker(value: string): Blocker {
  if (value === Blocker.CONCEPT) {
    return Blocker.CONCEPT;
  }
  if (value === Blocker.METHOD) {
    return Blocker.METHOD;
  }
  if (value === Blocker.MOTIVATION) {
    return Blocker.MOTIVATION;
  }
  if (value === Blocker.TIME) {
    return Blocker.TIME;
  }
  if (value === Blocker.BODY) {
    return Blocker.BODY;
  }
  return Blocker.NONE;
}
