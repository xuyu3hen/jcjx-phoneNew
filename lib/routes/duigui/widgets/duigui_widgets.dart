import 'package:flutter/material.dart';

const Color kDgPrimary = Color(0xFF1E40AF);
const Color kDgBg = Color(0xFFF1F5F9);
const Color kDgTitle = Color(0xFF0F172A);
const Color kDgSub = Color(0xFF64748B);
const Color kDgBorder = Color(0xFFE2E8F0);

Color dgResultColor(String? result) {
  switch (result) {
    case '1':
      return const Color(0xFF16A34A);
    case '2':
      return const Color(0xFFD97706);
    case '3':
      return const Color(0xFFDC2626);
    default:
      return const Color(0xFF94A3B8);
  }
}

Color dgProblemColor(String? level) {
  switch (level) {
    case 'RED':
      return const Color(0xFFB91C1C);
    case 'SERIOUS':
      return const Color(0xFFDC2626);
    case 'NORMAL':
      return const Color(0xFFD97706);
    case 'SLIGHT':
      return const Color(0xFF0EA5E9);
    default:
      return const Color(0xFF64748B);
  }
}

class DgStatusBadge extends StatelessWidget {
  const DgStatusBadge({
    super.key,
    required this.text,
    this.color = kDgPrimary,
    this.filled = false,
  });

  final String text;
  final Color color;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: filled ? color : color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withOpacity(0.35), width: 0.6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: filled ? Colors.white : color,
        ),
      ),
    );
  }
}

class DgSectionCard extends StatelessWidget {
  const DgSectionCard({
    super.key,
    this.title,
    this.icon,
    this.accent = kDgPrimary,
    required this.child,
    this.padding = const EdgeInsets.all(12),
    this.trailing,
  });

  final String? title;
  final IconData? icon;
  final Color accent;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: kDgBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A0F172A),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null && title!.isNotEmpty)
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: Row(
                children: [
                  Container(
                    width: 3,
                    height: 14,
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 6),
                  if (icon != null) ...[
                    Icon(icon, size: 15, color: accent),
                    const SizedBox(width: 4),
                  ],
                  Expanded(
                    child: Text(
                      title!,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: kDgTitle,
                      ),
                    ),
                  ),
                  if (trailing != null) trailing!,
                ],
              ),
            ),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

class DgInfoRow extends StatelessWidget {
  const DgInfoRow({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
    this.maxLines = 3,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 84,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12.5, color: kDgSub),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '—' : value,
              maxLines: maxLines,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.45,
                color: valueColor ?? kDgTitle,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class DgProgressBar extends StatelessWidget {
  const DgProgressBar({
    super.key,
    required this.value,
    this.height = 6,
    this.color = kDgPrimary,
    this.background = const Color(0xFFE2E8F0),
  });

  /// 0~1
  final double value;
  final double height;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    final v = value.isNaN ? 0.0 : value.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: LinearProgressIndicator(
        value: v,
        minHeight: height,
        backgroundColor: background,
        valueColor: AlwaysStoppedAnimation<Color>(color),
      ),
    );
  }
}

class DgEmptyState extends StatelessWidget {
  const DgEmptyState({
    super.key,
    this.text = '暂无数据',
    this.icon = Icons.inbox_outlined,
    this.onRetry,
  });

  final String text;
  final IconData icon;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 60, horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 54, color: const Color(0xFFCBD5E1)),
            const SizedBox(height: 12),
            Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: kDgSub),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 14),
              OutlinedButton(
                onPressed: onRetry,
                style: OutlinedButton.styleFrom(
                  foregroundColor: kDgPrimary,
                  side: const BorderSide(color: kDgPrimary),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),
                child: const Text('重新加载'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class DgErrorState extends StatelessWidget {
  const DgErrorState({super.key, required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return DgEmptyState(
      icon: Icons.wifi_off_outlined,
      text: message.isEmpty ? '加载失败，请重试' : message,
      onRetry: onRetry,
    );
  }
}

class DgBottomBar extends StatelessWidget {
  const DgBottomBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: kDgBorder)),
      ),
      child: SafeArea(top: false, child: child),
    );
  }
}

class DgPrimaryButton extends StatelessWidget {
  const DgPrimaryButton({
    super.key,
    required this.text,
    this.onPressed,
    this.loading = false,
    this.color = kDgPrimary,
    this.icon,
  });

  final String text;
  final VoidCallback? onPressed;
  final bool loading;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !loading;
    return SizedBox(
      height: 44,
      child: ElevatedButton(
        onPressed: enabled ? onPressed : null,
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor: enabled ? color : const Color(0xFF94A3B8),
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
        ),
        child: loading
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 18),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    text,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
