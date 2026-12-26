import 'package:flutter/material.dart';

import 'activity_controller.dart';

class FlagDialog extends StatefulWidget {
  const FlagDialog({super.key, required this.controller, this.destination});
  final ActivityController controller;
  final String? destination;

  @override
  State<FlagDialog> createState() => _FlagDialogState();
}

class _FlagDialogState extends State<FlagDialog> {
  late final _pattern = TextEditingController(text: widget.destination);
  final _name = TextEditingController();
  String _category = 'User-defined';
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _pattern.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim(), pattern = _pattern.text.trim();
    if (_saving || widget.controller.busy) return;
    if (name.isEmpty || pattern.isEmpty) {
      setState(() => _error = 'Enter a destination and a label.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    await widget.controller.addFlag(pattern, name, category: _category);
    if (!mounted) return;
    if (widget.controller.message == null) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _saving = false;
        _error = 'Couldn’t save. Check the domain or IP and try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: const Text('Add flag'),
      content: SizedBox(
        width: 410,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Highlight this address without blocking it. Domains include subdomains.',
              ),
              const SizedBox(height: 18),
              TextField(
                controller: _pattern,
                enabled: !_saving,
                autofocus: widget.destination == null,
                maxLength: 253,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: 'Domain or IP address',
                  hintText: 'example.org',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _name,
                enabled: !_saving,
                autofocus: widget.destination != null,
                maxLength: 100,
                onSubmitted: (_) => _save(),
                decoration: const InputDecoration(
                  labelText: 'Display label',
                  hintText: 'Name this destination',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                value: _category,
                decoration: const InputDecoration(labelText: 'Category'),
                items: [
                  for (final name in const [
                    'User-defined',
                    'Analytics',
                    'Advertising',
                    'Data broker',
                  ])
                    DropdownMenuItem(value: name, child: Text(name)),
                ],
                onChanged: _saving
                    ? null
                    : (v) => setState(() => _category = v!),
              ),
              if (_error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Save flag'),
        ),
      ],
    ),
  );
}
