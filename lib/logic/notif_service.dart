import 'dart:io';
import 'package:flutter/material.dart';
import 'package:awesome_notifications/awesome_notifications.dart';
import 'package:local_notifier/local_notifier.dart';
import 'package:alarm/alarm.dart';
import '../data/interfaces.dart';
import '../data/models.dart';

class NotificationService implements INotificationService {
  /// Cria os canais do Android. Também é usado com o app fechado.
  static Future<void> initChannels() async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    await AwesomeNotifications().initialize(
      null,
      [
        NotificationChannel(
          channelKey: 'alarm_channel',
          channelName: 'Alarmes',
          channelDescription: 'Canal para notificações de alarme com som.',
          defaultColor: Colors.blue,
          ledColor: Colors.white,
          importance: NotificationImportance.Max,
          channelShowBadge: true,
          locked: true,
          defaultRingtoneType: DefaultRingtoneType.Notification,
          playSound: true,
        ),
        // Separado e silencioso: a falha costuma ser de madrugada
        NotificationChannel(
          channelKey: 'backup_channel',
          channelName: 'Backup',
          channelDescription: 'Avisa quando o backup das notas não foi feito.',
          defaultColor: Colors.blue,
          importance: NotificationImportance.Low,
          playSound: false,
          enableVibration: false,
        ),
      ],
    );
  }

  static Future<void> showBackupAlert(String title, String body) async {
    if (!Platform.isAndroid && !Platform.isIOS) {
      await LocalNotification(title: title, body: body).show();
      return;
    }
    await AwesomeNotifications().createNotification(
      content: NotificationContent(
        id: 47970, // fixo: um aviso novo substitui o anterior
        channelKey: 'backup_channel',
        title: title,
        body: body,
      ),
    );
  }

  @override
  Future<void> init() async {
    if (Platform.isAndroid || Platform.isIOS) {
      await initChannels();
      Alarm.ringStream.stream.listen((alarmSettings) {
        _showAlarmNotification(alarmSettings);
      });
    }
  }

  @override
  Future<void> scheduleNotification(Entity entity) async {
    await cancelNotifications(entity);
    if (entity.type != EntityType.calendar || entity.dueDate == null) return;

    // CORRIGIDO: Usando o objeto aninhado NotificationSettings
    final mainAlarm = AlarmSettings(
      id: entity.id.hashCode,
      dateTime: entity.dueDate!,
      assetAudioPath: 'assets/sounds/alarm.mp3',
      volumeSettings:  VolumeSettings.fade(
        volume: 0.8,
        fadeDuration: const Duration(seconds: 3),
      ),
      notificationSettings: NotificationSettings(
        title: entity.title,
        body: 'Evento começando agora.',
      ),
    );
    await Alarm.set(alarmSettings: mainAlarm);

    for (final offset in entity.reminderOffsets) {
      final reminderTime = entity.dueDate!.subtract(offset);
      final reminderAlarm = AlarmSettings(
        id: entity.id.hashCode + offset.inMilliseconds,
        dateTime: reminderTime,
        assetAudioPath: 'assets/sounds/alarm.mp3',
        volumeSettings: VolumeSettings.fade(
          volume: 0.8,
          fadeDuration: const Duration(seconds: 3),
        ),
        notificationSettings: NotificationSettings(
          title: 'Lembrete: ${entity.title}',
          body: 'Começa em ${offset.inMinutes} minutos.',
        ),
      );
      await Alarm.set(alarmSettings: reminderAlarm);
    }
  }

  void _showAlarmNotification(AlarmSettings settings) {
    // CORRIGIDO: Acessando title e body a partir de notificationSettings
    final title = settings.notificationSettings.title ?? 'Alarme';
    final body = settings.notificationSettings.body ?? 'Seu alarme está tocando.';

    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      LocalNotification(title: title, body: body).show();
    } else {
      AwesomeNotifications().createNotification(
        content: NotificationContent(
          id: settings.id,
          channelKey: 'alarm_channel',
          title: title,
          body: body,
          category: NotificationCategory.Alarm,
          wakeUpScreen: true,
          fullScreenIntent: true,
        ),
      );
    }
  }

  @override
  Future<void> cancelNotifications(Entity entity) async {
    await Alarm.stop(entity.id.hashCode);
    for (final offset in entity.reminderOffsets) {
      await Alarm.stop(entity.id.hashCode + offset.inMilliseconds);
    }
  }

  @override
  Future<void> cancelAllNotifications() async {
    await Alarm.stopAll();
  }

  @override
  Future<bool> requestPermissions() async {
    if (Platform.isAndroid || Platform.isIOS) {
      final isAllowed = await AwesomeNotifications().isNotificationAllowed();
      if (!isAllowed) {
        return AwesomeNotifications().requestPermissionToSendNotifications();
      }
      return isAllowed;
    }
    return true;
  }

  /// Mostra uma notificação simples (para backup, etc.)
  Future<void> showNotification({
    required String title,
    required String body,
    int? id,
  }) async {
    final notificationId = id ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
    
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      LocalNotification(title: title, body: body).show();
    } else {
      await AwesomeNotifications().createNotification(
        content: NotificationContent(
          id: notificationId,
          channelKey: 'alarm_channel',
          title: title,
          body: body,
          notificationLayout: NotificationLayout.Default,
        ),
      );
    }
  }
}

