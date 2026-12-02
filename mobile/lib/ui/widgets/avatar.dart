import 'package:material_ui/material_ui.dart';

/// Round avatar with the first letter of [name], as WhatsApp shows for contacts without a photo.
/// Pass [icon] for groups and the broadcast channel.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, this.radius = 24, this.icon, this.online = false});

  final String name;
  final double radius;
  final IconData? icon;
  final bool online;

  static const palette = [
    Color(0xFF00A884), Color(0xFF53BDEB), Color(0xFFFFA726), Color(0xFFAB47BC),
    Color(0xFFEF5350), Color(0xFF5C6BC0), Color(0xFF26A69A), Color(0xFF8D6E63),
  ];

  @override
  Widget build(BuildContext context) {
    final color = palette[name.codeUnits.fold(0, (a, b) => a + b) % palette.length];
    return Stack(
      children: [
        CircleAvatar(
          radius: radius,
          backgroundColor: color,
          child: icon != null
              ? Icon(icon, color: Colors.white, size: radius)
              : Text(
                  name.isEmpty ? '?' : name.characters.first.toUpperCase(),
                  style: TextStyle(color: Colors.white, fontSize: radius * 0.85, fontWeight: FontWeight.w500),
                ),
        ),
        if (online)
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: radius * 0.5,
              height: radius * 0.5,
              decoration: BoxDecoration(
                color: const Color(0xFF25D366),
                shape: BoxShape.circle,
                border: Border.all(color: Theme.of(context).scaffoldBackgroundColor, width: 2),
              ),
            ),
          ),
      ],
    );
  }
}
