import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';

class SummaryKpiCard extends StatelessWidget {
  final String title;
  final String? gujaratiSubtitle;
  final String value;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  const SummaryKpiCard({
    super.key,
    required this.title,
    this.gujaratiSubtitle,
    required this.value,
    required this.icon,
    required this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, color: color, size: 20),
                  ),
                  if (onTap != null)
                    Icon(
                      Icons.arrow_forward_ios_rounded,
                      size: 13,
                      color: theme.colorScheme.outline,
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (gujaratiSubtitle != null && gujaratiSubtitle!.isNotEmpty)
                Text(
                  gujaratiSubtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.outline,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class StatusBadge extends StatelessWidget {
  final String label;
  final Color? customColor;

  const StatusBadge({
    super.key,
    required this.label,
    this.customColor,
  });

  @override
  Widget build(BuildContext context) {
    final color = customColor ?? AppTheme.statusColor(label);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class BranchFilterChips extends StatelessWidget {
  final List<Map<String, dynamic>> branches;
  final String? selectedBranchId;
  final ValueChanged<String?> onChanged;

  const BranchFilterChips({
    super.key,
    required this.branches,
    required this.selectedBranchId,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: const Text('All 3 PGs'),
              selected: selectedBranchId == null,
              onSelected: (_) => onChanged(null),
            ),
          ),
          ...branches.map((b) {
            final id = b['id'] as String;
            final name = (b['name'] as String?) ?? '';
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(name),
                selected: selectedBranchId == id,
                onSelected: (_) => onChanged(id),
              ),
            );
          }),
        ],
      ),
    );
  }
}

class SearchFilterHeader extends StatelessWidget {
  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String> onChanged;
  final List<Widget>? trailingActions;

  const SearchFilterHeader({
    super.key,
    required this.controller,
    required this.hintText,
    required this.onChanged,
    this.trailingActions,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              decoration: InputDecoration(
                hintText: hintText,
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: controller.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded, size: 18),
                        onPressed: () {
                          controller.clear();
                          onChanged('');
                        },
                      )
                    : null,
              ),
            ),
          ),
          if (trailingActions != null) ...[
            const SizedBox(width: 8),
            ...trailingActions!,
          ],
        ],
      ),
    );
  }
}

class AuditFooter extends StatelessWidget {
  final String? createdByName;
  final dynamic createdAt;
  final String? updatedByName;
  final dynamic updatedAt;

  const AuditFooter({
    super.key,
    this.createdByName,
    this.createdAt,
    this.updatedByName,
    this.updatedAt,
  });

  @override
  Widget build(BuildContext context) {
    final cAt = AppFormatters.parseDate(createdAt);
    final uAt = AppFormatters.parseDate(updatedAt);
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(
          color: Theme.of(context).colorScheme.outline,
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (createdByName != null)
          Text(
            'Created by $createdByName · ${AppFormatters.dateTime(cAt)}',
            style: style,
          ),
        if (updatedByName != null && updatedAt != null)
          Text(
            'Modified by $updatedByName · ${AppFormatters.dateTime(uAt)}',
            style: style,
          ),
      ],
    );
  }
}

class EmptyStateView extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? action;

  const EmptyStateView({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 54, color: theme.colorScheme.outline),
            const SizedBox(height: 12),
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            if (action != null) ...[
              const SizedBox(height: 16),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

class ErrorStateView extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;

  const ErrorStateView({
    super.key,
    required this.error,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline_rounded,
                size: 48, color: AppTheme.dangerColor),
            const SizedBox(height: 12),
            Text(
              'Unable to load data',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              error.toString(),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

String friendlyErrorMessage(Object error) {
  final raw = error.toString();
  if (raw.contains('duplicate key')) {
    return 'A record with this unique ID already exists.';
  }
  if (raw.contains('Unauthorized')) {
    return 'Access denied. Only active PG owners can perform this action.';
  }
  if (raw.contains('immutable')) {
    return 'Historical payment and expense records cannot be overwritten.';
  }
  return raw.replaceFirst('Exception: ', '');
}
