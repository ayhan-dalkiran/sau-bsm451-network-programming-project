import 'package:material_ui/material_ui.dart';

/// Round avatar with the first letter of [name], as WhatsApp shows for contacts without a photo.
/// Pass [icon] for groups and the broadcast channel.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, this.radius = 24, this.icon});

  final String name;
  final double radius;
  final IconData? icon;

  static const palette = [
    Color(0xFF00A884), Color(0xFF53BDEB), Color(0xFFFFA726), Color(0xFFAB47BC),
    Color(0xFFEF5350), Color(0xFF5C6BC0), Color(0xFF26A69A), Color(0xFF8D6E63),
  ];

  @override
  Widget build(BuildContext context) {
    final color = palette[name.codeUnits.fold(0, (a, b) => a + b) % palette.length];
    return CircleAvatar(
      radius: radius,
      backgroundColor: color,
      child: icon != null
          ? Icon(icon, color: Colors.white, size: radius)
          : Text(
              name.isEmpty ? '?' : name.characters.first.toUpperCase(),
              style: TextStyle(color: Colors.white, fontSize: radius * 0.85, fontWeight: FontWeight.w500),
            ),
    );
  }
}
