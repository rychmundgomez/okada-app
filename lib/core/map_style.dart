/// Google Maps style in the app's earth palette: sand land, moss parks,
/// terracotta highways, muted water. Points of interest and transit are
/// hidden so pickup and drop-off pins stand out.
const kOkadaMapStyle = '''
[
  {"elementType":"geometry","stylers":[{"color":"#E8DCC7"}]},
  {"elementType":"labels.text.fill","stylers":[{"color":"#4A4332"}]},
  {"elementType":"labels.text.stroke","stylers":[{"color":"#E8DCC7"}]},
  {"featureType":"poi","stylers":[{"visibility":"off"}]},
  {"featureType":"transit","stylers":[{"visibility":"off"}]},
  {"featureType":"poi.park","elementType":"geometry","stylers":[{"visibility":"on"},{"color":"#C5C9A2"}]},
  {"featureType":"road","elementType":"geometry","stylers":[{"color":"#F4ECDD"}]},
  {"featureType":"road.arterial","elementType":"geometry","stylers":[{"color":"#E3C49A"}]},
  {"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#C66B3D"}]},
  {"featureType":"road.highway","elementType":"labels.text.fill","stylers":[{"color":"#2E2A1F"}]},
  {"featureType":"water","elementType":"geometry","stylers":[{"color":"#9FB3A6"}]}
]
''';
