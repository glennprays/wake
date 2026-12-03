/// Steps a phone maker's own battery manager needs before it leaves an alarm
/// app alone. Pure lookup; the maker string is Android's Build.MANUFACTURER.
library;

class OemGuidance {
  const OemGuidance({required this.brand, required this.steps});

  /// Display name of the maker, e.g. "Infinix".
  final String brand;

  /// One to three short instructions, in the order to do them.
  final List<String> steps;
}

/// Transsion (Infinix, Tecno, itel) share one OS skin and one battery manager.
const _transsionSteps = [
  'In Settings, search for App launch and allow Wake.',
  'In Settings › Battery, set Wake to Unrestricted.',
  'Keep Wake out of the Freezer list.',
];

/// Guidance for [manufacturer], or null when the maker needs none.
OemGuidance? oemGuidanceFor(String? manufacturer) =>
    switch (manufacturer?.trim().toLowerCase()) {
      'infinix' => const OemGuidance(brand: 'Infinix', steps: _transsionSteps),
      'tecno' => const OemGuidance(brand: 'Tecno', steps: _transsionSteps),
      'itel' => const OemGuidance(brand: 'itel', steps: _transsionSteps),
      'xiaomi' || 'redmi' || 'poco' => const OemGuidance(
          brand: 'Xiaomi',
          steps: [
            'Security app › Permissions › Autostart: turn on Wake.',
            'Security app › Battery › App battery saver › Wake: No restrictions.',
            'In recent apps, drag Wake down to lock it.',
          ],
        ),
      'oppo' => const OemGuidance(
          brand: 'Oppo',
          steps: [
            'Hold the Wake icon › App info: turn on Allow auto start-up.',
            'App info › Battery usage: allow Run in background.',
            'In recent apps, lock Wake.',
          ],
        ),
      'realme' => const OemGuidance(
          brand: 'Realme',
          steps: [
            'Settings › Battery › App battery management › Wake: allow auto-launch and background activity.',
            'Settings › Apps › Special access › Display pop-up windows while running in the background: allow Wake.',
          ],
        ),
      'oneplus' => const OemGuidance(
          brand: 'OnePlus',
          steps: [
            "Settings › Battery › Battery optimization › Wake: Don't optimize.",
            'In recent apps, hold Wake and tap Lock.',
          ],
        ),
      'vivo' || 'iqoo' => const OemGuidance(
          brand: 'Vivo',
          steps: [
            'Settings › More settings › Applications › Autostart: turn on Wake.',
            'Settings › Battery › Background power consumption management: allow Wake.',
          ],
        ),
      'samsung' => const OemGuidance(
          brand: 'Samsung',
          steps: [
            'Settings › Battery › Background usage limits: turn off Put unused apps to sleep.',
            'In the same screen, add Wake to Never sleeping apps.',
          ],
        ),
      'huawei' || 'honor' => const OemGuidance(
          brand: 'Huawei',
          steps: [
            'Settings › Battery › App launch › Wake: Manage manually, all three switches on.',
          ],
        ),
      _ => null,
    };
