/// 双轨图标体系。
///
/// * 轨道 A —— 系统操作骨架：等粗细单色线性图标，中性底托，无彩色发光底块。
///   统一用 [LineIconBadge]。
/// * 轨道 B —— 生活与业务实体：3D 微拟物图标，统一放在完全一致的中性圆形底托里，
///   选中态只在圆底外加一圈动态主题色细描边。统一用 [EntityIcon]。
///
/// 3D 素材来自 Microsoft Fluent Emoji（MIT），由 `tool/fetch_3d_icons.dart` 拉取、
/// `tool/compress_icons.py` 压缩为 128x128 WebP，缺资源时平滑回退到线性图标。
library;

import 'package:flutter/material.dart';

import '../core/theme_tokens.dart';
import '../data/models.dart';

/// 内置 3D 图标库（与 `assets/icons/3d/<key>.webp` 一一对应）。
const List<String> kEntityIconKeys = <String>[
  'food',
  'coffee',
  'milk_tea',
  'fruit',
  'snack',
  'drink',
  'dessert',
  'transport',
  'taxi',
  'fuel',
  'car',
  'shopping',
  'clothes',
  'digital',
  'phone',
  'home',
  'rent',
  'utilities',
  'water',
  'medical',
  'medicine',
  'study',
  'education',
  'entertainment',
  'music',
  'travel',
  'hotel',
  'sport',
  'beauty',
  'pet',
  'gift',
  'red_packet',
  'express',
  'repair',
  'print',
  'office',
  'meeting',
  'overtime',
  'loan',
  'savings',
  'invest',
  'refund',
  'reimburse',
  'other',
  'salary',
  'bonus',
  'parttime',
  'transfer',
  'work_site',
  'tutor',
  'office_job',
  'tech_job',
  'service_job',
  'factory_job',
  'income_other',
];

/// 图标键 -> 资源路径。
String entityIconAssetPath(String key) => 'assets/icons/3d/$key.webp';

/// 分类实体 id：自定义图标偏好的键（存 SharedPreferences，不进备份 JSON）。
String categoryEntityId(LedgerType type, String name) =>
    'cat:${ledgerTypeValue(type)}:$name';

/// 工作实体 id：自定义图标偏好的键。
String workEntityId(String profileId) => 'work:$profileId';

/// 分类名 -> 图标键（关键词派生，不改备份格式）。
String resolveCategoryIconKey(String category, {required bool isIncome}) {
  final label = category.trim();
  bool has(List<String> words) => words.any(label.contains);

  // 内置分类先走精确表：保证每个内置分类 100% 唯一、绝不撞图。
  final exact = _exactCategoryIcons[label];
  if (exact != null) return exact;

  if (isIncome) {
    if (has(['工资', '薪', '结算'])) return 'salary';
    if (has(['奖金', '奖', '红包'])) return 'bonus';
    if (has(['兼职', '外快', '副业'])) return 'parttime';
    if (has(['投资', '理财', '收益', '分红'])) return 'invest';
    if (has(['退款', '退货'])) return 'refund';
    if (has(['报销'])) return 'reimburse';
    if (has(['转账', '收款'])) return 'transfer';
    if (has(['礼', '赠'])) return 'gift';
    return 'income_other';
  }

  if (has(['餐饮', '饭', '餐', '外卖', '食堂'])) return 'food';
  if (has(['咖啡'])) return 'coffee';
  if (has(['奶茶'])) return 'milk_tea';
  if (has(['水果'])) return 'fruit';
  if (has(['零食', '小吃'])) return 'snack';
  if (has(['饮料', '酒', '水吧'])) return 'drink';
  if (has(['甜点', '蛋糕', '甜品'])) return 'dessert';
  if (has(['交通', '公交', '地铁', '通勤'])) return 'transport';
  if (has(['打车', '出租'])) return 'taxi';
  if (has(['油', '加油'])) return 'fuel';
  if (has(['车', '停车', '高速'])) return 'car';
  if (has(['购物', '超市', '网购'])) return 'shopping';
  if (has(['衣', '服饰', '鞋'])) return 'clothes';
  if (has(['数码', '电脑', '手机', '电子'])) return 'digital';
  if (has(['话费', '通讯', '流量'])) return 'phone';
  if (has(['房租', '租金', '房贷'])) return 'rent';
  if (has(['水电', '电费', '燃气', '物业'])) return 'utilities';
  if (has(['水费'])) return 'water';
  if (has(['家居', '家具', '家电', '居住', '居家'])) return 'home';
  if (has(['医疗', '看病', '医院', '体检'])) return 'medical';
  if (has(['药'])) return 'medicine';
  if (has(['学习', '书', '资料'])) return 'study';
  if (has(['教育', '学费', '培训', '课程'])) return 'education';
  if (has(['娱乐', '游戏', '会员'])) return 'entertainment';
  if (has(['音乐', '演出', '电影'])) return 'music';
  if (has(['旅行', '机票', '车票'])) return 'travel';
  if (has(['酒店', '住宿'])) return 'hotel';
  if (has(['运动', '健身', '球'])) return 'sport';
  if (has(['美容', '化妆', '理发'])) return 'beauty';
  if (has(['宠物'])) return 'pet';
  if (has(['礼物', '人情'])) return 'gift';
  if (has(['红包', '压岁'])) return 'red_packet';
  if (has(['快递', '邮'])) return 'express';
  if (has(['维修', '保养'])) return 'repair';
  if (has(['打印', '复印'])) return 'print';
  if (has(['办公', '文具'])) return 'office';
  if (has(['会议', '会费'])) return 'meeting';
  if (has(['加班'])) return 'overtime';
  if (has(['贷款', '还款', '信用卡'])) return 'loan';
  if (has(['存款', '储蓄', '存钱'])) return 'savings';
  if (has(['投资', '理财'])) return 'invest';
  if (has(['退款', '退货'])) return 'refund';
  if (has(['报销'])) return 'reimburse';
  return 'other';
}

/// 内置分类的固定图标键（唯一且互不重复）。
const Map<String, String> _exactCategoryIcons = <String, String>{
  // 支出
  '餐饮': 'food',
  '交通': 'transport',
  '购物': 'shopping',
  '居住': 'home',
  '医疗': 'medical',
  '学习': 'study',
  '娱乐': 'entertainment',
  '其他支出': 'other',
  // 收入
  '工资': 'salary',
  '奖金': 'bonus',
  '兼职': 'parttime',
  '报销': 'reimburse',
  '其他收入': 'income_other',
};

/// 工作名 -> 图标键（多份工作身份）。
String resolveWorkIconKey(String name) {
  final label = name.trim();
  bool has(List<String> words) => words.any(label.contains);

  if (has(['工地', '施工', '建筑', '工程'])) return 'work_site';
  if (has(['家教', '辅导', '教师', '老师', '培训'])) return 'tutor';
  if (has(['办公', '行政', '文员', '坐班'])) return 'office_job';
  if (has(['程序', '开发', '设计', '技术', 'IT'])) return 'tech_job';
  if (has(['服务', '餐饮', '店员', '外卖', '骑手'])) return 'service_job';
  if (has(['工厂', '生产', '车间', '操作'])) return 'factory_job';
  if (has(['兼职', '零工', '日结'])) return 'parttime';
  return 'office_job';
}

/// 轨道 B：3D 微拟物实体图标，统一中性圆形底托。
class EntityIcon extends StatelessWidget {
  const EntityIcon({
    super.key,
    required this.iconKey,
    this.size = 52,
    this.selected = false,
    this.fallbackIcon,
  });

  final String iconKey;
  final double size;
  final bool selected;

  /// 资源缺失时回退的线性图标。
  final IconData? fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final base = colors.isDark
        ? colors.block
        : const Color(0xFFF2F4F8);
    final ring = selected
        ? BorderSide(color: colors.primary, width: 1.8)
        : BorderSide.none;
    // 图标占圆底 62%–68%，居中并垫一层极淡底部投影增强悬浮感。
    final inner = size * 0.66;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: base,
        shape: CircleBorder(side: ring),
        shadows: selected
            ? [
                BoxShadow(
                  color: colors.primary.withValues(alpha: 0.18),
                  blurRadius: 8,
                  spreadRadius: 1,
                ),
              ]
            : null,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            bottom: inner * 0.02,
            child: Container(
              width: inner * 0.62,
              height: inner * 0.14,
              decoration: BoxDecoration(
                color: Colors.black.withValues(
                  alpha: colors.isDark ? 0.34 : 0.10,
                ),
                borderRadius: BorderRadius.circular(inner),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: colors.isDark ? 0.30 : 0.10,
                    ),
                    blurRadius: inner * 0.14,
                  ),
                ],
              ),
            ),
          ),
          Image.asset(
            entityIconAssetPath(iconKey),
            width: inner,
            height: inner,
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) => Icon(
              fallbackIcon ?? Icons.category_outlined,
              size: size * 0.46,
              color: colors.text2,
            ),
          ),
        ],
      ),
    );
  }
}

/// 轨道 A：系统操作骨架的单色线性图标，中性底托、无彩色底块。
class LineIconBadge extends StatelessWidget {
  const LineIconBadge({
    super.key,
    required this.icon,
    this.size = 32,
    this.iconSize = 17,
    this.danger = false,
  });

  final IconData icon;
  final double size;
  final double iconSize;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final base = colors.isDark
        ? colors.block
        : const Color(0xFFF1F3F7);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: ShapeDecoration(color: base, shape: Radii.shape(size * 0.31)),
      child: Icon(
        icon,
        size: iconSize,
        color: danger ? colors.expense : colors.text2,
      ),
    );
  }
}

/// 内置图标库选择器：新建/编辑自定义分类与工作时调用。
Future<String?> showEntityIconPicker(BuildContext context, {String? current}) {
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    builder: (context) {
      final colors = context.colors;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '选择图标',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: colors.text,
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final cols = constraints.maxWidth < 316 ? 4 : 5;
                    final iconSize = constraints.maxWidth < 316 ? 48.0 : 52.0;
                    return GridView.count(
                      crossAxisCount: cols,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 10,
                      shrinkWrap: true,
                      children: [
                        for (final key in kEntityIconKeys)
                          InkWell(
                            borderRadius: BorderRadius.circular(24),
                            onTap: () => Navigator.of(context).pop(key),
                            child: Center(
                              child: EntityIcon(
                                iconKey: key,
                                size: iconSize,
                                selected: key == current,
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
