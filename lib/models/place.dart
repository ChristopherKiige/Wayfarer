import 'package:flutter/material.dart';


enum PlaceCategory {
  outdoors('Outdoors', Icons.park, Color(0xFF7FB77E)),
  food('Food', Icons.restaurant, Color(0xFFF2A65A)),
  culture('Culture', Icons.museum, Color(0xFF9B8AD8)),
  fun('Fun', Icons.local_activity, Color(0xFF5DA9E9));

  const PlaceCategory(this.label, this.icon, this.color);

  final String label;
  final IconData icon;
  final Color color;


  static PlaceCategory fromName(String? name) => PlaceCategory.values.firstWhere(
    (PlaceCategory c) => c.name == name,
    orElse: () => PlaceCategory.fun,
  );
}


class Place {
  const Place({
    required this.id,
    required this.name,
    required this.category,
    required this.kind,
    required this.latitude,
    required this.longitude,
    this.description = '',
    this.address = '',
    this.openingHours = '',
    this.website = '',
  });


  final String id;
  final String name;
  final PlaceCategory category;
  final String kind;
  final double latitude;
  final double longitude;
  final String description;
  final String address;
  final String openingHours;
  final String website;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'category': category.name,
    'kind': kind,
    'latitude': latitude,
    'longitude': longitude,
    'description': description,
    'address': address,
    'openingHours': openingHours,
    'website': website,
  };

  factory Place.fromJson(Map<String, dynamic> json) => Place(
    id: json['id'] as String,
    name: json['name'] as String,
    category: PlaceCategory.fromName(json['category'] as String?),
    kind: (json['kind'] as String?) ?? '',
    latitude: (json['latitude'] as num).toDouble(),
    longitude: (json['longitude'] as num).toDouble(),
    description: (json['description'] as String?) ?? '',
    address: (json['address'] as String?) ?? '',
    openingHours: (json['openingHours'] as String?) ?? '',
    website: (json['website'] as String?) ?? '',
  );
}
