/// Google Maps in the OKADA colours. Shops and transit are hidden so the
/// pickup, drop-off and rider stand out.
const kOkadaMapStyle = '''
[
  {"elementType":"geometry","stylers":[{"color":"#E8EEE9"}]},
  {"elementType":"labels.text.fill","stylers":[{"color":"#3B4A41"}]},
  {"elementType":"labels.text.stroke","stylers":[{"color":"#FFFFFF"}]},
  {"elementType":"labels.icon","stylers":[{"visibility":"off"}]},
  {"featureType":"poi.business","stylers":[{"visibility":"off"}]},
  {"featureType":"transit","stylers":[{"visibility":"off"}]},
  {"featureType":"poi.park","elementType":"geometry","stylers":[{"color":"#CFE3D4"}]},
  {"featureType":"road","elementType":"geometry","stylers":[{"color":"#FFFFFF"}]},
  {"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#FBEFC4"}]},
  {"featureType":"road.highway","elementType":"geometry.stroke","stylers":[{"color":"#E3CF8E"}]},
  {"featureType":"water","elementType":"geometry","stylers":[{"color":"#BBD6E6"}]}
]
''';
