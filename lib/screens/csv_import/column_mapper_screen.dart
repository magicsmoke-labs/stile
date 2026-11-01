import 'package:flutter/material.dart';
import 'package:stile/models/csv_import_model.dart';
import 'package:stile/services/firestore_service.dart';

class ColumnMapperScreen extends StatefulWidget {
  final String eventId;
  final CsvImportPreview preview;

  const ColumnMapperScreen({
    super.key,
    required this.eventId,
    required this.preview,
  });

  @override
  State<ColumnMapperScreen> createState() => _ColumnMapperScreenState();
}

class _ColumnMapperScreenState extends State<ColumnMapperScreen> {
  late Map<String, String?> _mapping;
  bool _isImporting = false;
  int? _importedCount;
  String? _errorMessage;

  static const _canonicalOptions = [
    'name',
    'firstName',
    'lastName',
    'email',
    'tier',
    'ticketId',
    'id',
  ];

  @override
  void initState() {
    super.initState();
    _mapping = Map.from(widget.preview.columnMapping);
  }

  Future<void> _import() async {
    // Validate required fields
    final mappedFields = _mapping.values.whereType<String>().toSet();
    final hasName = mappedFields.contains('name') ||
        (mappedFields.contains('firstName') && mappedFields.contains('lastName'));
    if (!hasName) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please map at least a "name" or "firstName" + "lastName" column.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    setState(() { _isImporting = true; _errorMessage = null; });

    try {
      final updatedPreview = widget.preview.copyWith(columnMapping: _mapping);
      final records = widget.preview.rows
          .map((row) => updatedPreview.resolveRow(row))
          .where((r) => (r['name'] as String?)?.isNotEmpty == true)
          .toList();

      final count = await FirestoreService.instance.batchWriteAttendees(
        widget.eventId,
        records,
      );

      setState(() { _importedCount = count; _isImporting = false; });
    } catch (e) {
      setState(() { _errorMessage = e.toString(); _isImporting = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_importedCount != null) {
      return _buildSuccessScreen();
    }

    return Scaffold(
      backgroundColor: const Color(0xFF121316),
      appBar: AppBar(title: const Text('Map Columns')),
      body: _isImporting
          ? const Center(
              child: SingleChildScrollView(
                physics: BouncingScrollPhysics(),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 16),
                    Text('Importing attendees…'),
                  ],
                ),
              ),
            )
          : Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildInstructions(),
                        const SizedBox(height: 16),
                        _buildMappingTable(),
                        const SizedBox(height: 16),
                        _buildDataPreview(),
                        if (_errorMessage != null) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.red.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(_errorMessage!, style: const TextStyle(color: Colors.red)),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                _buildImportButton(),
              ],
            ),
    );
  }

  Widget _buildInstructions() {
    return Card(
      color: Colors.blue.withValues(alpha: 0.08),
      child: const Padding(
        padding: EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(Icons.info_outline, color: Colors.blue, size: 20),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Verify that each CSV column is mapped to the correct field. Unmapped columns are stored as custom metadata.',
                style: TextStyle(fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMappingTable() {
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text('Column Assignments', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          const Divider(height: 1),
          ...widget.preview.headers.map((header) {
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: Text(
                      header,
                      style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13),
                    ),
                  ),
                  const Icon(Icons.arrow_forward, size: 16, color: Colors.grey),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 3,
                    child: DropdownButton<String?>(
                      value: _mapping[header],
                      isExpanded: true,
                      underline: const SizedBox.shrink(),
                      hint: const Text('unmapped', style: TextStyle(color: Colors.grey, fontSize: 12)),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('— unmapped —', style: TextStyle(color: Colors.grey)),
                        ),
                        ..._canonicalOptions.map(
                          (field) => DropdownMenuItem<String?>(
                            value: field,
                            child: Text(field),
                          ),
                        ),
                      ],
                      onChanged: (value) {
                        setState(() {
                          // Remove any existing mapping to this field (avoid duplicates)
                          _mapping.updateAll((k, v) => v == value ? null : v);
                          _mapping[header] = value;
                        });
                      },
                    ),
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _buildDataPreview() {
    final previewRows = widget.preview.rows.take(3).toList();
    if (previewRows.isEmpty) return const SizedBox.shrink();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Data Preview (first 3 rows)', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            ...previewRows.asMap().entries.map((entry) {
              final row = entry.value;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Text('${entry.key + 1}.', style: TextStyle(color: Colors.grey[500], fontSize: 12)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: widget.preview.headers.asMap().entries.map((h) {
                          final value = h.key < row.length ? row[h.key].toString() : '';
                          final mapped = _mapping[h.value];
                          return Chip(
                            label: Text(
                              '${mapped ?? h.value}: $value',
                              style: const TextStyle(fontSize: 10),
                            ),
                            backgroundColor: mapped != null
                                ? Colors.green.withValues(alpha: 0.1)
                                : Colors.grey.withValues(alpha: 0.1),
                            padding: EdgeInsets.zero,
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildImportButton() {
    final isLandscape = MediaQuery.of(context).orientation == Orientation.landscape;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: isLandscape ? 8 : 16),
      color: Theme.of(context).colorScheme.surface,
      child: SizedBox(
        width: double.infinity,
        child: ElevatedButton.icon(
          icon: const Icon(Icons.cloud_upload),
          label: Text('Import ${widget.preview.rows.length} Attendees'),
          style: ElevatedButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.primary,
            foregroundColor: Theme.of(context).colorScheme.onPrimary,
            padding: EdgeInsets.symmetric(vertical: isLandscape ? 10 : 16),
          ),
          onPressed: _import,
        ),
      ),
    );
  }

  Widget _buildSuccessScreen() {
    final total = _importedCount ?? 0;

    return Scaffold(
      backgroundColor: const Color(0xFF121316),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.check_circle, color: Colors.green, size: 80),
                const SizedBox(height: 16),
                Text(
                  '$total Attendees Processed',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  '$total attendee records processed and synced successfully.',
                  style: const TextStyle(color: Colors.white70, fontSize: 14),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.green.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.greenAccent.withValues(alpha: 0.3)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.shield_outlined, size: 18, color: Colors.greenAccent),
                      SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'Active wristbands and gate check-in states were preserved.',
                          style: TextStyle(color: Colors.greenAccent, fontSize: 13),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                ElevatedButton.icon(
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Back to Home'),
                  onPressed: () => Navigator.popUntil(context, (r) => r.isFirst),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
