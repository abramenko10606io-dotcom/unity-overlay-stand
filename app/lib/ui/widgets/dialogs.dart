import 'package:material_ui/material_ui.dart';

/// Returns the entered text, or null when cancelled.
Future<String?> askText(BuildContext context, String title, {String initial = ''}) =>
    showDialog<String>(context: context, builder: (_) => _TextDialog(title, initial));

class _TextDialog extends StatefulWidget {
  const _TextDialog(this.title, this.initial);

  final String title;
  final String initial;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, _text.text.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(controller: _text, autofocus: true, onSubmitted: (_) => _done()),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
          FilledButton(onPressed: _done, child: const Text('Готово')),
        ],
      );
}

Future<bool> confirm(BuildContext context, String title, String action) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(action)),
        ],
      ),
    ) ??
    false;
