import 'package:material_ui/material_ui.dart';

import 'theme.dart';

enum Tone { ok, warn, err, none }

Tone toneFor(String s) {
  if (s.startsWith('✅') || s.startsWith('🟢')) return Tone.ok;
  if (s.startsWith('❌') || s.startsWith('🔴')) return Tone.err;
  if (s.startsWith('⚠️') ||
      s.startsWith('⏳') ||
      s.startsWith('📡') ||
      s.startsWith('📝')) {
    return Tone.warn;
  }
  return Tone.none;
}

Color toneColor(Tone t) {
  switch (t) {
    case Tone.ok:
      return M3.ok;
    case Tone.warn:
      return M3.warn;
    case Tone.err:
      return M3.err;
    case Tone.none:
      return M3.onSurface;
  }
}

Color toneSoft(Tone t) {
  switch (t) {
    case Tone.ok:
      return M3.softOk;
    case Tone.warn:
      return M3.softWarn;
    case Tone.err:
      return M3.softErr;
    case Tone.none:
      return M3.softNone;
  }
}

/// Material 3 白色圓角卡片 + 微陰影 + 標題圖示圈。
class M3Card extends StatelessWidget {
  final String title;
  final IconData? icon;
  final Widget? trailing;
  final Widget child;
  final EdgeInsetsGeometry padding;

  const M3Card({
    super.key,
    required this.title,
    this.icon,
    this.trailing,
    required this.child,
    this.padding = const EdgeInsets.all(18),
  });

  @override
  Widget build(BuildContext context) {
    final titleRow = Row(
      children: [
        if (icon != null) ...[
          IconBadge(icon: icon!),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: M3.onSurface,
            ),
          ),
        ),
      ],
    );

    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: M3.surface,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(
            color: Color(0x12000000),
            blurRadius: 14,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (trailing == null)
            titleRow
          else
            LayoutBuilder(
              builder: (context, c) {
                // 寬版：標題與右側提示同一列（提示限制在右半邊，太長自動換行）。
                // 窄版（手機）：提示移到標題下一行，避免擠壓標題或右側溢出。
                if (c.maxWidth >= 560) {
                  return Row(
                    children: [
                      Expanded(child: titleRow),
                      const SizedBox(width: 12),
                      Flexible(child: trailing!),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [titleRow, const SizedBox(height: 6), trailing!],
                );
              },
            ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class IconBadge extends StatelessWidget {
  final IconData icon;
  final double size;

  const IconBadge({super.key, required this.icon, this.size = 32});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        color: M3.primaryContainer,
        shape: BoxShape.circle,
      ),
      child: Icon(icon, size: size * 0.55, color: M3.onPrimaryContainer),
    );
  }
}

/// 狀態膠囊（依開頭 emoji 自動決定底色與字色）。
class StatusPill extends StatelessWidget {
  final String text;
  final EdgeInsetsGeometry padding;

  const StatusPill({
    super.key,
    required this.text,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
  });

  @override
  Widget build(BuildContext context) {
    final tone = toneFor(text);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: toneSoft(tone),
        borderRadius: BorderRadius.circular(12),
      ),
      child: SelectableText(
        text,
        style: TextStyle(
          color: toneColor(tone),
          fontSize: 13,
          height: 1.4,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

/// 小型狀態徽章（例如 服務執行中 / 未啟動）。
class StateChip extends StatelessWidget {
  final String text;
  final Tone tone;

  const StateChip({super.key, required this.text, required this.tone});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: toneSoft(tone),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: toneColor(tone),
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// 小字提示。
class HintText extends StatelessWidget {
  final String text;

  const HintText(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 12,
        color: M3.onSurfaceVariant,
        height: 1.4,
      ),
    );
  }
}

/// 圓角表格（表頭 + 可選取列）。
class SimpleTable extends StatelessWidget {
  final List<String> headers;
  final List<int> flex;
  final List<List<String>> rows;
  final int? selectedIndex;
  final ValueChanged<int>? onTap;
  final double tableHeight;
  final String emptyText;

  const SimpleTable({
    super.key,
    required this.headers,
    required this.flex,
    required this.rows,
    this.selectedIndex,
    this.onTap,
    this.tableHeight = 150,
    this.emptyText = '尚無資料',
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: M3.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: M3.divider),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            color: const Color(0xFFF5F1FA),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: [
                for (var i = 0; i < headers.length; i++)
                  Expanded(
                    flex: flex[i],
                    child: Text(
                      headers[i],
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: M3.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1, color: M3.divider),
          SizedBox(
            height: tableHeight,
            child: rows.isEmpty
                ? Center(
                    child: Text(
                      emptyText,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: M3.onSurfaceVariant,
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: EdgeInsets.zero,
                    itemCount: rows.length,
                    separatorBuilder: (_, _) =>
                        const Divider(height: 1, color: M3.divider),
                    itemBuilder: (context, i) {
                      final selected = selectedIndex == i;
                      return InkWell(
                        onTap: onTap == null ? null : () => onTap!(i),
                        child: Container(
                          color: selected ? M3.primaryContainer : M3.surface,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          child: Row(
                            children: [
                              for (var c = 0; c < rows[i].length; c++)
                                Expanded(
                                  flex: flex[c],
                                  child: Text(
                                    rows[i][c],
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: selected
                                          ? M3.onPrimaryContainer
                                          : M3.onSurface,
                                      fontWeight: selected
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// 帶下拉選單外觀的受控下拉按鈕。
class M3Dropdown<T> extends StatelessWidget {
  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final String hint;

  const M3Dropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.hint = '請選擇',
  });

  @override
  Widget build(BuildContext context) {
    final hasValue = items.any((it) => it.value == value);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: M3.surfaceVariant,
        borderRadius: BorderRadius.circular(12),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: hasValue ? value : null,
          isExpanded: true,
          hint: Text(
            hint,
            style: const TextStyle(fontSize: 13, color: M3.onSurfaceVariant),
          ),
          icon: const Icon(
            Icons.expand_more_rounded,
            color: M3.onSurfaceVariant,
          ),
          borderRadius: BorderRadius.circular(16),
          dropdownColor: M3.surface,
          style: const TextStyle(fontSize: 14, color: M3.onSurface),
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }
}
