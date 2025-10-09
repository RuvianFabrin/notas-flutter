/// Utilitários para formatação de tempo
class TimeUtils {
  /// Formata minutos em uma string legível (Tempo: x anos, x meses, x dias, x horas, x minutos)
  static String formatTimeSpent(int minutes) {
    if (minutes == 0) return '';
    
    final years = minutes ~/ 525600; // 365 dias * 24 horas * 60 minutos
    final remainingAfterYears = minutes % 525600;
    
    final months = remainingAfterYears ~/ 43800; // 30 dias * 24 horas * 60 minutos
    final remainingAfterMonths = remainingAfterYears % 43800;
    
    final days = remainingAfterMonths ~/ 1440; // 24 horas * 60 minutos
    final remainingAfterDays = remainingAfterMonths % 1440;
    
    final hours = remainingAfterDays ~/ 60;
    final mins = remainingAfterDays % 60;
    
    final parts = <String>[];
    
    if (years > 0) parts.add('$years ano${years > 1 ? 's' : ''}');
    if (months > 0) parts.add('$months mês${months > 1 ? 'es' : ''}');
    if (days > 0) parts.add('$days dia${days > 1 ? 's' : ''}');
    if (hours > 0) parts.add('$hours hora${hours > 1 ? 's' : ''}');
    if (mins > 0) parts.add('$mins minuto${mins > 1 ? 's' : ''}');
    
    if (parts.isEmpty) return '';
    
    return 'Tempo: ${parts.join(', ')}';
  }

  /// Versão compacta para uso em interfaces menores
  static String formatTimeSpentCompact(int minutes) {
    if (minutes == 0) return '';
    
    final years = minutes ~/ 525600;
    final remainingAfterYears = minutes % 525600;
    
    final months = remainingAfterYears ~/ 43800;
    final remainingAfterMonths = remainingAfterYears % 43800;
    
    final days = remainingAfterMonths ~/ 1440;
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