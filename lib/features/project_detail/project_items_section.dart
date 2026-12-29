import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:uuid/uuid.dart';
import '../../db/database.dart';
import '../../providers.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_dimensions.dart';
import '../../theme/app_text.dart';

/// Issues, Bugs, and Feature requests tracker for a single project.
class ProjectItemsSection extends ConsumerStatefulWidget {
  const ProjectItemsSection({super.key, required this.projectId});
  final String projectId;

  @override
  ConsumerState<ProjectItemsSection> createState() =>
      _ProjectItemsSectionState();
}

class _ProjectItemsSectionState extends ConsumerState<ProjectItemsSection> {
  String _filter = 'all'; // all | bug | issue | feature

  @override
  Widget build(BuildContext context) {
    final itemsAsync = ref.watch(projectItemsProvider(widget.projectId));

    return itemsAsync.when(
      loading: () => const SizedBox(height: 48),
      error: (_, __) => const SizedBox(),
      data: (items) {
        final openCount = items.where((i) => i.status != 'resolved').length;
        final bugCount = items.where((i) => i.type == 'bug' && i.status != 'resolved').length;
        final issueCount = items.where((i) => i.type == 'issue' && i.status != 'resolved').length;
        final featureCount = items.where((i) => i.type == 'feature' && i.status != 'resolved').length;

        final filtered = _filter == 'all'
            ? items
            : items.where((i) => i.type == _filter).toList();

        // Sort: open/in_progress first, resolved last
        final sorted = [...filtered]..sort((a, b) {
            final aRes = a.status == 'resolved' ? 1 : 0;
            final bRes = b.status == 'resolved' ? 1 : 0;
            if (aRes != bRes) return aRes.compareTo(bRes);
            return b.createdAt.compareTo(a.createdAt);
          });

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Filter bar + Add button
            Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _FilterChip(
                          label: 'All ($openCount)',
                          selected: _filter == 'all',
                          onTap: () => setState(() => _filter = 'all'),
                        ),
                        _FilterChip(
                          label: 'Bugs ($bugCount)',
                          selected: _filter == 'bug',
                          accent: AppColors.zoneCriticalFg,
                          onTap: () => setState(() => _filter = 'bug'),
                        ),
                        _FilterChip(
                          label: 'Issues ($issueCount)',
                          selected: _filter == 'issue',
                          accent: AppColors.zoneDriftingFg,
                          onTap: () => setState(() => _filter = 'issue'),
                        ),
                        _FilterChip(
                          label: 'Features ($featureCount)',
                          selected: _filter == 'feature',
                          accent: AppColors.gold,
                          onTap: () => setState(() => _filter = 'feature'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () => _showAddItemSheet(context),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppColors.gold.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.gold.withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.add_rounded, size: 14, color: AppColors.gold),
                        const SizedBox(width: 4),
                        Text('Add', style: AppText.label().copyWith(color: AppColors.gold)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            if (sorted.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppDim.pad16),
                decoration: BoxDecoration(
                  color: AppColors.surface1,
                  borderRadius: BorderRadius.circular(AppDim.radiusCard),
                  border: Border.all(color: AppColors.borderDefault),
                ),
                child: Text(
                  items.isEmpty
                      ? 'No bugs, issues, or feature requests logged yet.'
                      : 'No items in this filter.',
                  style: AppText.body().copyWith(color: AppColors.textMuted),
                ),
              )
            else
              ...sorted.map((item) => _ProjectItemCard(
                    item: item,
                    onToggleResolved: () {
                      final next =
                          item.status == 'resolved' ? 'open' : 'resolved';
                      ref
                          .read(projectItemDaoProvider)
                          .updateStatus(item.id, next);
                    },
                    onTap: () => _showEditItemSheet(context, item),
                  )),
          ],
        );
      },
    );
  }

  void _showAddItemSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ItemEditorSheet(
        projectId: widget.projectId,
        ref: ref,
        initialType: _filter == 'all' ? 'bug' : _filter,
      ),
    );
  }

  void _showEditItemSheet(BuildContext context, ProjectItem item) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ItemEditorSheet(
        projectId: widget.projectId,
        ref: ref,
        existing: item,
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.accent,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final activeColor = accent ?? AppColors.gold;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? activeColor.withValues(alpha: 0.18) : AppColors.surface1,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? activeColor : AppColors.borderDefault,
          ),
        ),
        child: Text(
          label,
          style: AppText.label().copyWith(
            fontSize: 10.5,
            color: selected ? activeColor : AppColors.textSecondary,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _ProjectItemCard extends StatelessWidget {
  const _ProjectItemCard({
    required this.item,
    required this.onToggleResolved,
    required this.onTap,
  });

  final ProjectItem item;
  final VoidCallback onToggleResolved;
  final VoidCallback onTap;

  Color get _typeFg => switch (item.type) {
        'bug' => AppColors.zoneCriticalFg,
        'issue' => AppColors.zoneDriftingFg,
        'feature' => AppColors.gold,
        _ => AppColors.textSecondary,
      };

  Color get _typeBg => switch (item.type) {
        'bug' => AppColors.zoneCriticalBg,
        'issue' => AppColors.zoneDriftingBg,
        'feature' => AppColors.gold.withValues(alpha: 0.14),
        _ => AppColors.surface2,
      };

  @override
  Widget build(BuildContext context) {
    final isResolved = item.status == 'resolved';

    return GestureDetector(
      onTap: onTap,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 220),
        opacity: isResolved ? 0.55 : 1.0,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(AppDim.pad12),
          decoration: BoxDecoration(
            color: AppColors.surface1,
            borderRadius: BorderRadius.circular(AppDim.radiusCard),
            border: Border.all(
              color: isResolved
                  ? AppColors.borderDefault
                  : _typeFg.withValues(alpha: 0.25),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: onToggleResolved,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 22,
                  height: 22,
                  margin: const EdgeInsets.only(top: 1),
                  decoration: BoxDecoration(
                    color: isResolved
                        ? AppColors.zoneActiveFg.withValues(alpha: 0.2)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: isResolved
                          ? AppColors.zoneActiveFg
                          : AppColors.borderStrong,
                    ),
                  ),
                  child: isResolved
                      ? const Icon(Icons.check_rounded,
                          size: 14, color: AppColors.zoneActiveFg)
                      : null,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: _typeBg,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            item.type.toUpperCase(),
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              color: _typeFg,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          item.priority.toUpperCase(),
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 9,
                            color: item.priority == 'critical' ||
                                    item.priority == 'high'
                                ? AppColors.zoneColdFg
                                : AppColors.textMuted,
                          ),
                        ),
                        if (item.status == 'in_progress') ...[
                          const SizedBox(width: 6),
                          Text(
                            '· IN PROGRESS',
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 9,
                              color: AppColors.gold,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      item.title,
                      style: AppText.body().copyWith(
                        color: isResolved
                            ? AppColors.textSecondary
                            : AppColors.textPrimary,
                        fontWeight: FontWeight.w500,
                        decoration:
                            isResolved ? TextDecoration.lineThrough : null,
                      ),
                    ),
                    if (item.description != null &&
                        item.description!.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        item.description!,
                        style: AppText.body().copyWith(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ItemEditorSheet extends StatefulWidget {
  const _ItemEditorSheet({
    required this.projectId,
    required this.ref,
    this.existing,
    this.initialType = 'bug',
  });

  final String projectId;
  final WidgetRef ref;
  final ProjectItem? existing;
  final String initialType;

  @override
  State<_ItemEditorSheet> createState() => _ItemEditorSheetState();
}

class _ItemEditorSheetState extends State<_ItemEditorSheet> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _descCtrl;
  late String _type;
  late String _priority;
  late String _status;

  static const _types = ['bug', 'issue', 'feature'];
  static const _priorities = ['low', 'medium', 'high', 'critical'];
  static const _statuses = ['open', 'in_progress', 'resolved'];

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.existing?.title ?? '');
    _descCtrl = TextEditingController(text: widget.existing?.description ?? '');
    _type = widget.existing?.type ?? widget.initialType;
    _priority = widget.existing?.priority ?? 'medium';
    _status = widget.existing?.status ?? 'open';
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) return;

    final dao = widget.ref.read(projectItemDaoProvider);
    final desc = _descCtrl.text.trim();

    if (widget.existing == null) {
      await dao.insertItem(ProjectItemsCompanion.insert(
        id: const Uuid().v4(),
        projectId: widget.projectId,
        type: _type,
        title: title,
        description: Value(desc.isEmpty ? null : desc),
        priority: Value(_priority),
        status: Value(_status),
        createdAt: DateTime.now(),
        resolvedAt: _status == 'resolved'
            ? Value(DateTime.now())
            : const Value(null),
      ));
    } else {
      await dao.updateItem(ProjectItemsCompanion(
        id: Value(widget.existing!.id),
        type: Value(_type),
        title: Value(title),
        description: Value(desc.isEmpty ? null : desc),
        priority: Value(_priority),
        status: Value(_status),
        resolvedAt: _status == 'resolved'
            ? Value(widget.existing!.resolvedAt ?? DateTime.now())
            : const Value(null),
      ));
    }

    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: const BoxDecoration(
          color: AppColors.surface2,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          border: Border(top: BorderSide(color: AppColors.borderStrong)),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    isEdit ? 'Edit Item' : 'New Bug / Issue / Feature',
                    style: AppText.title(),
                  ),
                  const Spacer(),
                  if (isEdit)
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded,
                          color: Colors.redAccent, size: 20),
                      onPressed: () async {
                        await widget.ref
                            .read(projectItemDaoProvider)
                            .deleteItem(widget.existing!.id);
                        if (context.mounted) Navigator.pop(context);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text('TYPE', style: AppText.label()),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: _types.map((t) {
                  final sel = _type == t;
                  return ChoiceChip(
                    label: Text(t.toUpperCase()),
                    selected: sel,
                    onSelected: (_) => setState(() => _type = t),
                    selectedColor: AppColors.gold,
                    backgroundColor: AppColors.surface1,
                    labelStyle: TextStyle(
                      color: sel ? Colors.black : AppColors.textSecondary,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                    showCheckmark: false,
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _titleCtrl,
                autofocus: !isEdit,
                style: AppText.bodyWhite(),
                decoration: const InputDecoration(
                  hintText: 'Title (e.g. Fix OAuth refresh race)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _descCtrl,
                maxLines: 3,
                style: AppText.bodyWhite(),
                decoration: const InputDecoration(
                  hintText: 'Details / reproduction / acceptance criteria (optional)',
                ),
              ),
              const SizedBox(height: 14),
              Text('PRIORITY', style: AppText.label()),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: _priorities.map((p) {
                  final sel = _priority == p;
                  return ChoiceChip(
                    label: Text(p.toUpperCase()),
                    selected: sel,
                    onSelected: (_) => setState(() => _priority = p),
                    selectedColor: AppColors.gold,
                    backgroundColor: AppColors.surface1,
                    labelStyle: TextStyle(
                      color: sel ? Colors.black : AppColors.textSecondary,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                    showCheckmark: false,
                  );
                }).toList(),
              ),
              if (isEdit) ...[
                const SizedBox(height: 14),
                Text('STATUS', style: AppText.label()),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: _statuses.map((s) {
                    final sel = _status == s;
                    return ChoiceChip(
                      label: Text(s.replaceAll('_', ' ').toUpperCase()),
                      selected: sel,
                      onSelected: (_) => setState(() => _status = s),
                      selectedColor: AppColors.gold,
                      backgroundColor: AppColors.surface1,
                      labelStyle: TextStyle(
                        color: sel ? Colors.black : AppColors.textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                      showCheckmark: false,
                    );
                  }).toList(),
                ),
              ],
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _save,
                  child: Text(isEdit ? 'Save Changes' : 'Add to Project'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
