import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
    FlutterLocalNotificationsPlugin();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    tz.initializeTimeZones();

    const androidSettings =
        AndroidInitializationSettings('@mipmap/launcher_icon');
    const iosSettings = DarwinInitializationSettings();
    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );
    await flutterLocalNotificationsPlugin.initialize(initSettings);
    await flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
  } catch (_) {}

  runApp(const EventPulseApp());
}

class AppColors {
  static const primary = Color(0xFF0D9488);
  static const secondary = Color(0xFF14B8A6);
  static const accent = Color(0xFFEA580C);
  static const background = Color(0xFFF0FDFA);
  static const surface = Color(0xFFFFFFFF);
  static const foreground = Color(0xFF134E4A);
  static const mutedForeground = Color(0xFF475569);
  static const border = Color(0xFF99F6E4);
  static const destructive = Color(0xFFDC2626);
}

class EventPulseApp extends StatelessWidget {
  const EventPulseApp({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = GoogleFonts.plusJakartaSansTextTheme().apply(
      bodyColor: AppColors.foreground,
      displayColor: AppColors.foreground,
    );

    return MaterialApp(
      title: 'EventPulse',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: AppColors.background,
        textTheme: textTheme,
        colorScheme: const ColorScheme.light(
          primary: AppColors.primary,
          secondary: AppColors.secondary,
          tertiary: AppColors.accent,
          surface: AppColors.surface,
          onSurface: AppColors.foreground,
          error: AppColors.destructive,
        ),
        cardTheme: CardThemeData(
          color: AppColors.surface,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: AppColors.border, width: 1),
          ),
        ),
      ),
      home: const MainShell(),
    );
  }
}

class EventItem {
  final String id;
  String title;
  String timeRange;
  String category;
  String location;
  DateTime date;
  int hour;
  int minute;
  bool isCompleted;

  EventItem({
    required this.id,
    required this.title,
    required this.timeRange,
    required this.category,
    required this.location,
    DateTime? date,
    this.hour = 9,
    this.minute = 0,
    this.isCompleted = false,
  }) : date = date ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'timeRange': timeRange,
        'category': category,
        'location': location,
        'date': date.toIso8601String(),
        'hour': hour,
        'minute': minute,
        'isCompleted': isCompleted,
      };

  factory EventItem.fromJson(Map<String, dynamic> json) => EventItem(
        id: json['id'] as String,
        title: json['title'] as String,
        timeRange: json['timeRange'] as String,
        category: json['category'] as String,
        location: json['location'] as String,
        date: DateTime.tryParse(json['date'] as String? ?? '') ?? DateTime.now(),
        hour: json['hour'] as int? ?? 9,
        minute: json['minute'] as int? ?? 0,
        isCompleted: json['isCompleted'] as bool? ?? false,
      );
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _selectedIndex = 0;
  String _selectedCategory = 'All';
  DateTime _selectedDate = DateTime.now();
  bool _remindersEnabled = true;
  String _defaultCategory = 'Work';

  List<EventItem> _events = [];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  String _dateKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _loadData() async {
    final prefs = await SharedPreferences.getInstance();
    final todayKey = _dateKey(DateTime.now());
    final lastDate = prefs.getString('last_opened_date');

    final rawEvents = prefs.getString('events_list');
    List<EventItem> loaded;
    if (rawEvents != null) {
      final decoded = jsonDecode(rawEvents) as List<dynamic>;
      loaded = decoded
          .map((e) => EventItem.fromJson(e as Map<String, dynamic>))
          .toList();
    } else {
      loaded = [];
    }

    // Next day: auto-delete completed tasks, keep incomplete ones
    if (lastDate != null && lastDate != todayKey) {
      loaded.removeWhere((e) => e.isCompleted);
    }

    if (!mounted) return;
    setState(() {
      _events = loaded;
      _remindersEnabled = prefs.getBool('reminders_enabled') ?? true;
      _defaultCategory = prefs.getString('default_category') ?? 'Work';
    });

    await prefs.setString('last_opened_date', todayKey);
    await _saveEvents(prefs);
  }

  Future<void> _saveEvents([SharedPreferences? existingPrefs]) async {
    final prefs = existingPrefs ?? await SharedPreferences.getInstance();
    final encoded = jsonEncode(_events.map((e) => e.toJson()).toList());
    await prefs.setString('events_list', encoded);
  }

  Future<void> _saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('reminders_enabled', _remindersEnabled);
    await prefs.setString('default_category', _defaultCategory);
  }

  Future<void> _scheduleNotification(EventItem event) async {
    if (!_remindersEnabled || event.isCompleted) {
      await _cancelNotification(event);
      return;
    }

    final scheduled = DateTime(
      event.date.year,
      event.date.month,
      event.date.day,
      event.hour,
      event.minute,
    );
    if (scheduled.isBefore(DateTime.now())) return;

    const androidDetails = AndroidNotificationDetails(
      'event_reminders',
      'Event Reminders',
      channelDescription: 'Notifications for upcoming events',
      importance: Importance.high,
      priority: Priority.high,
    );
    const details = NotificationDetails(
      android: androidDetails,
      iOS: DarwinNotificationDetails(),
    );

    await flutterLocalNotificationsPlugin.zonedSchedule(
      event.id.hashCode,
      event.title,
      '${event.timeRange} • ${event.location}',
      tz.TZDateTime.from(scheduled, tz.local),
      details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
    );
  }

  Future<void> _cancelNotification(EventItem event) async {
    await flutterLocalNotificationsPlugin.cancel(event.id.hashCode);
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  void _openQuickAddSheet({EventItem? existingEvent}) {
    final isEditing = existingEvent != null;
    final titleController =
        TextEditingController(text: existingEvent?.title ?? '');
    TimeOfDay selectedTime = existingEvent != null
        ? TimeOfDay(hour: existingEvent.hour, minute: existingEvent.minute)
        : TimeOfDay.now();
    final locationController =
        TextEditingController(text: existingEvent?.location ?? 'TBD');
    String category = existingEvent?.category ?? _defaultCategory;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 20,
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
        ),
        child: StatefulBuilder(
          builder: (context, setModalState) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isEditing ? 'Edit Event' : 'Quick Add Event',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: titleController,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: 'Event title...',
                  filled: true,
                  fillColor: AppColors.background,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              InkWell(
                onTap: () async {
                  final picked = await showTimePicker(
                    context: context,
                    initialTime: selectedTime,
                  );
                  if (picked != null) {
                    setModalState(() => selectedTime = picked);
                  }
                },
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.access_time,
                          size: 20, color: AppColors.primary),
                      const SizedBox(width: 10),
                      Text(
                        'Time: ${selectedTime.format(context)}',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: locationController,
                decoration: InputDecoration(
                  hintText: 'Location...',
                  filled: true,
                  fillColor: AppColors.background,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: ['Work', 'Personal', 'Deadlines'].map((cat) {
                  final selected = category == cat;
                  return ChoiceChip(
                    label: Text(cat),
                    selected: selected,
                    selectedColor: AppColors.primary.withValues(alpha: 0.15),
                    onSelected: (_) => setModalState(() => category = cat),
                  );
                }).toList(),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () {
                    final title = titleController.text.trim();
                    if (title.isNotEmpty) {
                      final timeRange = selectedTime.format(context);
                      final location = locationController.text.trim().isNotEmpty
                          ? locationController.text.trim()
                          : 'TBD';
                      setState(() {
                        if (isEditing) {
                          existingEvent.title = title;
                          existingEvent.timeRange = timeRange;
                          existingEvent.hour = selectedTime.hour;
                          existingEvent.minute = selectedTime.minute;
                          existingEvent.location = location;
                          existingEvent.category = category;
                          _scheduleNotification(existingEvent);
                        } else {
                          final newEvent = EventItem(
                            id: DateTime.now().toIso8601String(),
                            title: title,
                            timeRange: timeRange,
                            hour: selectedTime.hour,
                            minute: selectedTime.minute,
                            category: category,
                            location: location,
                            date: _selectedIndex == 1
                                ? _selectedDate
                                : DateTime.now(),
                          );
                          _events.add(newEvent);
                          _scheduleNotification(newEvent);
                        }
                      });
                      _saveEvents();
                      Navigator.pop(ctx);
                    }
                  },
                  child: Text(
                    isEditing ? 'Save Changes' : 'Add Event',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final todayEvents = _events
        .where((e) =>
            _isSameDay(e.date, DateTime.now()) &&
            (_selectedCategory == 'All' || e.category == _selectedCategory))
        .toList();

    final pages = [
      _buildTodayView(todayEvents),
      _buildCalendarView(),
      _buildHistoryView(),
      _buildProfileView(),
    ];

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              ['Today', 'Calendar', 'History', 'Profile'][_selectedIndex],
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 24,
                color: AppColors.foreground,
              ),
            ),
            Text(
              '${_events.where((e) => !e.isCompleted).length} upcoming events',
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.mutedForeground,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
      body: pages[_selectedIndex],
      floatingActionButton: _selectedIndex < 2
          ? FloatingActionButton(
              onPressed: () => _openQuickAddSheet(),
              backgroundColor: AppColors.accent,
              foregroundColor: Colors.white,
              child: const Icon(Icons.add_rounded, size: 28),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        backgroundColor: AppColors.surface,
        indicatorColor: AppColors.primary.withValues(alpha: 0.15),
        selectedIndex: _selectedIndex,
        onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.today_outlined),
            selectedIcon: Icon(Icons.today, color: AppColors.primary),
            label: 'Today',
          ),
          NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(Icons.calendar_month, color: AppColors.primary),
            label: 'Calendar',
          ),
          NavigationDestination(
            icon: Icon(Icons.history_outlined),
            selectedIcon: Icon(Icons.history, color: AppColors.primary),
            label: 'History',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person, color: AppColors.primary),
            label: 'Profile',
          ),
        ],
      ),
    );
  }

  Widget _buildTodayView(List<EventItem> events) {
    final categories = ['All', 'Work', 'Personal', 'Deadlines'];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: categories.map((cat) {
              final isSelected = _selectedCategory == cat;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(cat),
                  selected: isSelected,
                  selectedColor: AppColors.primary,
                  labelStyle: TextStyle(
                    color: isSelected ? Colors.white : AppColors.foreground,
                    fontWeight: FontWeight.w600,
                  ),
                  onSelected: (_) => setState(() => _selectedCategory = cat),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 16),
        if (events.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppColors.primary, AppColors.secondary],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text(
                    'UP NEXT',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  events.first.title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${events.first.timeRange} • ${events.first.location}',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.9),
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 20),
        if (events.isEmpty)
          const Center(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Text(
                'No events for today. Tap + to add one!',
                style: TextStyle(color: AppColors.mutedForeground),
              ),
            ),
          )
        else
          ...events.map(_buildEventCard),
      ],
    );
  }

  Widget _buildCalendarView() {
    final now = DateTime.now();
    final weekDays = List.generate(7, (i) => now.add(Duration(days: i)));
    const dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final dayEvents =
        _events.where((e) => _isSameDay(e.date, _selectedDate)).toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SizedBox(
          height: 82,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: weekDays.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (context, idx) {
              final day = weekDays[idx];
              final isSelected = _isSameDay(day, _selectedDate);
              final hasEvents = _events.any((e) => _isSameDay(e.date, day));
              return GestureDetector(
                onTap: () => setState(() => _selectedDate = day),
                child: Container(
                  width: 58,
                  decoration: BoxDecoration(
                    color: isSelected ? AppColors.primary : AppColors.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isSelected ? AppColors.primary : AppColors.border,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        dayNames[day.weekday - 1],
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isSelected
                              ? Colors.white70
                              : AppColors.mutedForeground,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${day.day}',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color:
                              isSelected ? Colors.white : AppColors.foreground,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: hasEvents
                              ? (isSelected ? Colors.white : AppColors.accent)
                              : Colors.transparent,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 20),
        if (dayEvents.isEmpty)
          const Center(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Text(
                'No events scheduled for this day.',
                style: TextStyle(color: AppColors.mutedForeground),
              ),
            ),
          )
        else
          ...dayEvents.map(_buildEventCard),
      ],
    );
  }

  Widget _buildHistoryView() {
    final completed = _events.where((e) => e.isCompleted).toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (completed.isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () {
                setState(() => _events.removeWhere((e) => e.isCompleted));
                _saveEvents();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Cleared completed events')),
                );
              },
              icon: const Icon(Icons.delete_sweep_outlined,
                  color: AppColors.destructive),
              label: const Text(
                'Clear Completed',
                style: TextStyle(color: AppColors.destructive),
              ),
            ),
          ),
        if (completed.isEmpty)
          const Center(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 60),
              child: Text(
                'No completed events yet.\nCheck off an event to see it here!',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.mutedForeground),
              ),
            ),
          )
        else
          ...completed.map(_buildEventCard),
      ],
    );
  }

  Widget _buildProfileView() {
    final total = _events.length;
    final done = _events.where((e) => e.isCompleted).length;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 28,
                  backgroundColor: AppColors.primary,
                  child: Icon(Icons.person, color: Colors.white, size: 28),
                ),
                const SizedBox(width: 16),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'EventPulse User',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$done of $total events completed',
                      style: const TextStyle(color: AppColors.mutedForeground),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Column(
            children: [
              SwitchListTile(
                title: const Text('Event Reminders'),
                subtitle: const Text('Notify before upcoming events'),
                value: _remindersEnabled,
                activeThumbColor: AppColors.primary,
                onChanged: (val) {
                  setState(() => _remindersEnabled = val);
                  _saveSettings();
                },
              ),
              const Divider(height: 1),
              ListTile(
                title: const Text('Default Category'),
                trailing: DropdownButton<String>(
                  value: _defaultCategory,
                  underline: const SizedBox(),
                  items: ['Work', 'Personal', 'Deadlines']
                      .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setState(() => _defaultCategory = val);
                      _saveSettings();
                    }
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEventCard(EventItem event) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 8,
          ),
          leading: Checkbox(
            value: event.isCompleted,
            activeColor: AppColors.primary,
            onChanged: (val) {
              setState(() => event.isCompleted = val ?? false);
              _saveEvents();
              if (event.isCompleted) {
                _cancelNotification(event);
              } else {
                _scheduleNotification(event);
              }
            },
          ),
          title: Text(
            event.title,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              decoration:
                  event.isCompleted ? TextDecoration.lineThrough : null,
            ),
          ),
          subtitle: Text(
            '${event.timeRange} • ${event.location}',
            style: const TextStyle(color: AppColors.mutedForeground),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.border),
                ),
                child: Text(
                  event.category,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
              ),
              PopupMenuButton<String>(
                icon: const Icon(
                  Icons.more_vert,
                  color: AppColors.mutedForeground,
                ),
                onSelected: (value) {
                  if (value == 'edit') {
                    _openQuickAddSheet(existingEvent: event);
                  } else if (value == 'delete') {
                    setState(() {
                      _events.removeWhere((e) => e.id == event.id);
                    });
                    _cancelNotification(event);
                    _saveEvents();
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Event deleted')),
                    );
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: 'edit',
                    child: Row(
                      children: [
                        Icon(Icons.edit_outlined, size: 18),
                        SizedBox(width: 8),
                        Text('Edit'),
                      ],
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(
                          Icons.delete_outline,
                          size: 18,
                          color: AppColors.destructive,
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Delete',
                          style: TextStyle(color: AppColors.destructive),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
