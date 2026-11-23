# NTHU Mate

English | [繁體中文](README.md)

NTHU Mate is a macOS campus app for students of National Tsing Hua University (NTHU). It brings your timetable, campus shuttles, buses at the main gate, the academic calendar, library seats, dorm laundry and more into one window, with desktop widgets and a menu bar panel so you can see your next class and next bus without opening a browser.

NTHU Mate is built on [NTHUMods](https://nthumods.com) and is the macOS version of NTHUMods. It is not an official app of National Tsing Hua University.

- Project home: [github.com/Yucheng0208/NTHUMate](https://github.com/Yucheng0208/NTHUMate)
- Latest version: [Releases](https://github.com/Yucheng0208/NTHUMate/releases)
- Report a problem or suggest a feature: [Issues](https://github.com/Yucheng0208/NTHUMate/issues)

## Contents

- [Requirements](#requirements)
- [Installation](#installation)
- [Features](#features)
- [Desktop widgets](#desktop-widgets)
- [Menu bar panel](#menu-bar-panel)
- [Appearance and personalisation](#appearance-and-personalisation)
- [Data sources](#data-sources)
- [Privacy](#privacy)
- [FAQ](#faq)
- [Building from source](#building-from-source)
- [Issues and contributing](#issues-and-contributing)
- [License and credits](#license-and-credits)

## Requirements

- macOS 14 Sonoma or later (macOS 26 or later recommended for the new app icon style)
- An internet connection for live data; the last downloaded data is shown while offline

## Installation

1. Download `NTHU Mate.app` from [Releases](https://github.com/Yucheng0208/NTHUMate/releases) and drag it into your Applications folder.
2. If macOS says the developer cannot be verified the first time you open it, right-click the app in Finder and choose Open.
3. On first launch the app downloads this semester's courses, the shuttle timetable and the academic calendar.

## Features

### Timetable

- Week grid and list views, with the current time and your ongoing or next class highlighted.
- Search and add this semester's courses, or paste a share link from the NTHUMods website to import a whole timetable.
- Add your own items (clubs, part-time work and so on) by period or by clock time.
- Custom colour for every course.
- Optional notifications before a class starts and before it ends; the end-of-class notification includes your next class and room.

### Period times

- Change the start and end time of every period, and hide periods you never use (such as the noon period or evening periods).
- The timetable, widgets and notifications all use your times.

### Course tools

- Course search: filter by semester, department, general education category, language, level, credits, day and period; show only courses with seats left or courses that do not clash with your timetable.
- Course page: times and rooms, restrictions, syllabus, past grade statistics, other semesters, change history and PTT reviews.
- Course changes, course insights, course modules, room timetables and community timetables.

### Academic planning

- Grades and GPA: enter scores or letter grades to calculate your term and cumulative GPA using the NTHU grade scale.
- Graduation planner: track completed, in-progress and planned credits for each requirement category.

### Transport

- Campus shuttle and Nanda shuttle: today, weekday and weekend timetables, a countdown to the next bus and estimated arrival at each stop.
- Gate buses: city buses, intercity buses and the pilot bus that stop at the main gate, with a live board sorted by arrival time. Pin the routes you use.
- YouBike: bikes, e-bikes and free docks at stations around campus. Pin the stations you use.

### Academic calendar

- List and month views.
- Add your own events and hide school events you do not need.
- Show calendars from the macOS Calendar app (iCloud, Google and others). Read-only.

### Campus live information

- Campus overview: weather, library, sports venues, laundry and dining at a glance.
- Library seats by branch or by space type.
- Sports venues: current headcount and how busy each venue is.
- Dorm laundry: live status and remaining time of every washer and dryer; set your own dorm.
- Campus announcements, dining and shops (with opening status) and the campus directory.

### Campus map

- Campus buildings on a map; search by building name or room code (for example "DELTA 210").
- Approximate coordinates of each building, your classes there today, and walking directions.
- Click the map icon next to a room in your timetable to jump to that building.

## Desktop widgets

Right-click the desktop, choose Edit Widgets and search for "NTHU Mate". Every widget comes in small, medium and large sizes.

| Widget | Shows |
| --- | --- |
| Bus | Next campus or Nanda shuttle; choose the line and direction |
| Timetable | Next class, today's classes or the whole week |
| Schedule | Academic calendar, your own events and imported Mac calendars |
| Gate buses (pinned) | Live or scheduled arrivals for your pinned routes |
| YouBike | Bikes available at your pinned stations |

To choose the line and direction of the bus widget, right-click it and choose Edit.

## Menu bar panel

The NTHU Mate icon appears in the menu bar at the top of the screen. Click it to open the panel. In Appearance and Settings, under Menu bar panel, you can:

- Choose which sections to show and their order: today's classes, campus shuttle, gate buses, YouBike, your dorm's laundry, upcoming events and weather.
- Choose the text next to the icon: next class, next campus shuttle, next class or otherwise next shuttle, or icon only.

## Appearance and personalisation

- Interface language: Traditional Chinese, English, or follow the system.
- Appearance: light, dark or follow the system, plus a black and white mode that turns every colour into grayscale.
- Accent colour, background colour, timetable palettes (presets and your own) and bus line colours.
- Widgets follow the language and colours set in the app.

## Data sources

Whenever the school publishes data, NTHU Mate reads it directly from the original source. The NTHUMods API is used only for data that the school does not publish. Every page shows its data sources at the bottom.

| Data | Source |
| --- | --- |
| Campus shuttle, Nanda shuttle | NTHU General Affairs shuttle timetable pages |
| Academic calendar | NTHU Office of Academic Affairs calendar (public Google Calendar) |
| This semester's courses, room timetables | NTHU academic information system open course data |
| Dining, announcements, directory | NTHU Student Association API |
| Sports venue headcount | NTHU Physical Education Office gate counter |
| Library seats | NTHU Library seat system |
| Dorm laundry | WipePay live laundry status |
| YouBike | YouBike official open data |
| Weather | Open-Meteo |
| City and intercity bus timetables | MOTC TDX data (bundled with the app) and the Howtai Bus timetable |
| Campus map | OpenStreetMap (bundled with the app) |
| Enrolment, other semesters, syllabus, grade statistics, modules and insights, course changes, community timetables, PTT reviews, live bus tracking | NTHUMods API |

If you prefer not to use NTHUMods services, turn off "Use NTHUMods services" in Appearance and Settings, under Data sources. The features in the last row of the table are then disabled; everything else keeps working.

Some intercity routes do not publish stop times. For these, the app estimates arrival times from the operator's departure times plus a typical travel time, and marks them as estimated. Actual times depend on traffic.

## Privacy

- Your timetable, custom items, custom events, grades and graduation plan are stored only on your Mac and are never uploaded.
- When you show Mac calendars, the app only reads the calendars you choose. It never changes or uploads events.
- The app only downloads public data from the services listed under Data sources. No sign-in is needed and no personal data is collected.

## FAQ

**A widget says it cannot read the app's data**

Open NTHU Mate once so it can save its data, then wait for the widget to refresh. If the message stays, remove the widget and add it again.

**I do not get class notifications**

Check that notifications are allowed in System Settings, under Notifications, NTHU Mate. Then use "Send test notification" in the app, under Appearance and Settings, Class notifications.

**Course search does not find courses from other semesters**

The school's open course data only covers the current semester. Searching other semesters requires "Use NTHUMods services".

**Gate buses show no live tracking**

Live tracking is only available for city buses and requires "Use NTHUMods services". Intercity buses show timetable or estimated times only.

**The app icon did not update**

Quit and reopen the app. If the Dock still shows the old icon, remove the app from the Dock and add it again.

## Building from source

Requires macOS 14 or later and Xcode 16 or later.

1. Clone this repository:

   ```bash
   git clone https://github.com/Yucheng0208/NTHUMate.git
   ```

2. Open `NTHUMate.xcodeproj` in Xcode.
3. Under Signing and Capabilities for both the `NTHUMate` and `NTHUMateWidgets` targets, choose your development team (a free Apple ID works). The app also builds and runs without a team.
4. Select the `NTHUMate` scheme and press Run.

To change the bundle ID or build settings, edit `scripts/generate_xcodeproj.py` and run:

```bash
python3 scripts/generate_xcodeproj.py
```

Project layout:

| Folder | Contents |
| --- | --- |
| `App` | Main window, menu bar panel, feature screens and settings |
| `Widgets` | Desktop widgets |
| `Shared` | Data models, data sources, storage, theme and localisation shared by the app and widgets |
| `Config` | Info.plist and entitlements files |
| `scripts` | Script that generates the Xcode project |

## Issues and contributing

This project is maintained by [Yucheng0208](https://github.com/Yucheng0208). Please report problems and feature requests in [Issues](https://github.com/Yucheng0208/NTHUMate/issues); pull requests are welcome. When reporting a problem, include your macOS version, the app version (Appearance and Settings, About NTHU Mate) and the page where it happened.

## License and credits

This project is licensed under the [GNU General Public License v3.0](LICENSE).

NTHU Mate is built on NTHUMods (courseweb) and reuses its data formats and parts of its logic. Thanks to the NTHUMods team and all contributors. If you distribute this app or a modified version, you must provide the source code and keep the original authors' copyright notices.

Campus map data © OpenStreetMap contributors, licensed under ODbL 1.0. All other data belongs to its original providers.
