// 接口参考中按使用场景归类的目录、对账与委托操作。
import type { ToolGroup } from './api-mcp';

export const additionalTools: ToolGroup[] = [
  { id: 'mcp-copies', title: '副本与对账', tools: [
    { name: 'list_cd_albums', title: '读取全库 CD 目录', scope: 'collection:list', write: false, http: 'GET /api/collection/cd-albums',
      does: '按艺人与专辑名列出全库 CD。', ret: '专辑、版本与副本数', args: [
        { k: 'cursor', v: '下一页游标' },
      ] },
    { name: 'find_copies', title: '查副本当前资料', scope: 'record:correct', write: false, http: '仅 MCP',
      does: '更正前按编号或名称定位副本。', ret: '副本状态与版本号', args: [
        { k: 'id', v: '副本 ID' },
        { k: 'q', v: '搜索词' },
        { k: 'by', v: '匹配字段' },
        { k: 'cursor', v: '下一页游标' },
      ] },
    { name: 'update_listing_status', title: '同步商品状态', scope: 'listing:sync', write: true, http: '仅 MCP',
      does: '同步已核实的闲鱼改价、下架或重新上架。', ret: '更新后的关联状态', args: [
        { k: 'id', v: '副本 ID', need: true },
        { k: 'revision', v: '当前版本', need: true },
        { k: 'itemId', v: '商品号', need: true },
        { k: 'status', v: 'online 或 offline', need: true },
        { k: 'price', v: '有活动价时只取活动价' },
        { k: 'verifiedAt', v: '核实时间', need: true },
      ] },
    { name: 'list_open_orders', title: '列出未完成的闲鱼订单', scope: 'trading:write', write: false, http: '仅 MCP',
      does: '核对未完成的闲鱼订单。', ret: '订单与待补信息', args: [
      ] },
  ] },
  { id: 'mcp-wanted', title: '委托查询与维护', tools: [
    { name: 'list_wanted', title: '查委托里在找的专辑', scope: 'reserve:read', write: false, http: '仅 MCP',
      does: '按关键词或状态查委托。', ret: '委托明细和版本号', args: [
        { k: 'q', v: '关键词' },
        { k: 'status', v: '条目状态' },
      ] },
    { name: 'search_albums', title: '搜索专辑', scope: 'catalog:read', write: false, http: '仅 MCP',
      does: '按文字查找作品。', ret: '作品候选', args: [
        { k: 'text', v: '艺人或专辑名', need: true },
      ] },
    { name: 'get_album_details', title: '专辑详情与版本', scope: 'catalog:read', write: false, http: '仅 MCP',
      does: '读取作品与版本资料。', ret: '作品详情与发行版本', args: [
        { k: 'candidate', v: '作品候选引用', need: true },
        { k: 'medium', v: '介质' },
      ] },
    { name: 'list_wanted_targets', title: '列出委托归属', scope: 'reserve:read reserve:add', write: false, http: '仅 MCP',
      does: '核对委托归属。', ret: '客户与委托单', args: [
      ] },
    { name: 'edit_wanted', title: '改委托要求或备注', scope: 'reserve:edit reserve:read', write: true, http: '仅 MCP',
      does: '修改版本要求或备注。完整管理直接写入，其他连接由本人在手机审批。', ret: '审批请求', args: [
        { k: 'expected', v: '预期原值', need: true },
        { k: 'revision', v: '版本号', need: true },
        { k: 'changes', v: '修改内容', need: true },
      ] },
    { name: 'repair_wanted_metadata', title: '原地修复委托', scope: 'reserve:repair reserve:read', write: true, http: '仅 MCP',
      does: '按原值预览修复，核对后提交计划。', ret: '预览或回执', args: [
        { k: 'revision', v: '版本号' },
        { k: 'items', v: '待修复条目' },
        { k: 'dryRun', v: '预览' },
        { k: 'plan', v: '已核对的计划' },
      ] },
    { name: 'withdraw_wanted', title: '撤销本次新增', scope: 'reserve:write', write: true, http: '仅 MCP',
      does: '撤销本次新增且未再修改的条目。', ret: '撤销回执', args: [
        { k: 'plan', v: '新增回执中的 undo', need: true },
      ] },
    { name: 'update_wanted_status', title: '改委托条目的状态', scope: 'reserve:write', write: true, http: '仅 MCP',
      does: '登记找到或恢复待找。', ret: '更新后的条目', args: [
        { k: 'itemId', v: '委托条目 ID', need: true },
        { k: 'status', v: '目标状态', need: true },
        { k: 'recordId', v: '副本 ID' },
        { k: 'revision', v: '版本号', need: true },
      ] },
  ] },
];
