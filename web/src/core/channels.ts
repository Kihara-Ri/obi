// 售出渠道的特殊值。「私人」= 私下成交（朋友、预定交付）：没有平台，不收平台扣费，总是邮寄。
export const PRIVATE_CHANNEL = '私人';
export const isPrivateChannel = (c?: string | null) => (c || '').trim() === PRIVATE_CHANNEL;
