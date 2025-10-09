import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Dialog para adicionar tempo gasto em um projeto
class TimeTrackingDialog extends StatefulWidget {
  final int currentMinutes;
  
  const TimeTrackingDialog({
    super.key,
    required this.currentMinutes,
  });

  static Future<int?> show(BuildContext context, int currentMinutes) {
    return showDialog<int>(
      context: context,
      builder: (context) => TimeTrackingDialog(currentMinutes: currentMinutes),
    );
  }

  @override
  State<TimeTrackingDialog> createState() => _TimeTrackingDialogState();
}

class _TimeTrackingDialogState extends State<TimeTrackingDialog> {
  final _minutesController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _minutesController.dispose();
    super.dispose();
  }

  void _addTime() {
    if (_formKey.currentState!.validate()) {
      final minutesToAdd = int.parse(_minutesController.text);
      final newTotal = widget.currentMinutes + minutesToAdd;
      Navigator.of(context).pop(newTotal);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.access_time),
          SizedBox(width: 8),
          Text('Adicionar Tempo'),
        ],
      ),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tempo atual: ${_formatTimeSpent(widget.currentMinutes)}',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _minutesController,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Minutos a adicionar',
                border: OutlineInputBorder(),
                suffixText: 'min',
                helperText: 'Digite apenas números',
              ),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Por favor, insira os minutos';
                }
                final minutes = int.tryParse(value);
                if (minutes == null || minutes <= 0) {
                  return 'Por favor, insira um número maior que zero';
                }
                if (minutes > 10080) { // 1 semana em minutos
                  return 'Máximo de 10.080 minutos (1 semana)';
                }
                return null;
              },
              onFieldSubmitted: (_) => _addTime(),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceVariant,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Conversões rápidas:',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  const Text('• 1 hora = 60 min'),
                  const Text('• 1 dia (8h) = 480 min'),
                  const Text('• 1 semana (40h) = 2.400 min'),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        ElevatedButton(
          onPressed: _addTime,
          child: const Text('Adicionar'),
        ),
      ],
    );
  }

  String _formatTimeSpent(int minutes) {
    if (minutes == 0) return 'Nenhum tempo registrado';
    
    final years = minutes ~/ 525600; // 365 dias * 24 horas * 60 minutos
    final remainingAfterYears = minutes % 525600;
    
    final months = remainingAfterYears ~/ 43800; // 30 dias * 24 horas * 60 minutos
    final remainingAfterMonths = remainingAfterYears % 43800;
    
    final days = remainingAfterMonths ~/ 1440; // 24 horas * 60 minutos
    final remainingAfterDays = remainingAfterMonths % 1440;
    
    final hours = remainingAfterDays ~/ 60;
    final mins = remainingAfterDays % 60;
    
    final parts = <String>[];
    
    if (years > 0) parts.add('${years}a');
    if (months > 0) parts.add('${months}m');
    if (days > 0) parts.add('${days}d');
    if (hours > 0) parts.add('${hours}h');
    if (mins > 0) parts.add('${mins}min');
    
    return parts.isEmpty ? '0min' : parts.join(' ');
  }
}