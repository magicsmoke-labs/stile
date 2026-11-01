import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stile/models/csv_import_model.dart';
import 'package:stile/screens/csv_import/column_mapper_screen.dart';
import 'package:stile/services/csv_service.dart';

class CsvImportScreen extends ConsumerStatefulWidget {
  final String eventId;
  final bool showAppBar;
  const CsvImportScreen({
    super.key,
    required this.eventId,
    this.showAppBar = true,
  });

  @override
  ConsumerState<CsvImportScreen> createState() => _CsvImportScreenState();
}

class _CsvImportScreenState extends ConsumerState<CsvImportScreen> {
  bool _isLoading = false;
  CsvImportPreview? _preview;
  String? _error;

  Future<void> _pickFile() async {
    setState(() { _isLoading = true; _error = null; });
    try {
      final preview = await CsvService.instance.pickAndParse();
      if (preview == null) {
        setState(() => _isLoading = false);
        return;
      }
      if (preview.headers.isEmpty) {
        setState(() { _error = 'CSV file is empty or invalid.'; _isLoading = false; });
        return;
      }
      setState(() { _preview = preview; _isLoading = false; });
    } catch (e) {
      setState(() { _error = e.toString(); _isLoading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final body = Padding(
      padding: const EdgeInsets.all(16),
      child: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _preview == null
              ? _buildPickerPrompt()
              : _buildPreviewCard(),
    );

    if (!widget.showAppBar) return body;

    return Scaffold(
      backgroundColor: const Color(0xFF121316),
      appBar: AppBar(title: const Text('Import Attendees')),
      body: body,
    );
  }

  Widget _buildPickerPrompt() {
    return Center(
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.file_upload_outlined, size: 72, color: Colors.grey[600]),
            const SizedBox(height: 16),
            Text(
              'Select a CSV file',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              'The file should contain attendee name, email, and ticket tier columns.',
              style: TextStyle(color: Colors.grey[500]),
              textAlign: TextAlign.center,
            ),
            if (_error != null) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(_error!, style: const TextStyle(color: Colors.red)),
              ),
            ],
            const SizedBox(height: 24),
            ElevatedButton.icon(
              icon: const Icon(Icons.folder_open),
              label: const Text('Choose CSV File'),
              onPressed: _pickFile,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreviewCard() {
    final p = _preview!;
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.check_circle, color: Colors.green),
                      const SizedBox(width: 8),
                      Text(
                        'File loaded: ${p.rows.length} records',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text('Columns detected: ${p.headers.join(', ')}',
                      style: TextStyle(color: Colors.grey[400], fontSize: 12)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text('Column Mapping Preview', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: p.headers.map((h) {
                final mapped = p.columnMapping[h];
                return ListTile(
                  dense: true,
                  leading: Icon(
                    mapped != null ? Icons.check : Icons.help_outline,
                    color: mapped != null ? Colors.green : Colors.orange,
                    size: 20,
                  ),
                  title: Text(h, style: const TextStyle(fontSize: 13)),
                  trailing: Text(
                    mapped != null ? '→ $mapped' : 'unmapped (custom)',
                    style: TextStyle(
                      color: mapped != null ? Colors.blue[300] : Colors.grey,
                      fontSize: 12,
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.refresh),
                  label: const Text('Change File'),
                  onPressed: () => setState(() => _preview = null),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.tune),
                  label: const Text('Review & Import'),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ColumnMapperScreen(
                        eventId: widget.eventId,
                        preview: p,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
