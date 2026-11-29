import 'package:flutter/material.dart';

/// Common purchases offered in KasyaBa? so the user can start with one tap.
/// The name and price are only a starting point: both stay editable, because
/// prices change and differ between shops.
///
/// To change what is offered, edit this file.
///
/// - The iPhone prices are Apple's Philippine launch prices for the 256GB
///   models, as reported in the news in 2026.
/// - All other prices are rounded sample amounts. Please check them.
class PurchasePreset {
  final String name;
  final int price;

  const PurchasePreset(this.name, this.price);
}

class PresetCategory {
  final String name;
  final IconData icon;
  final List<PurchasePreset> items;

  const PresetCategory(this.name, this.icon, this.items);
}

const List<PresetCategory> kPurchasePresets = [
  PresetCategory('Phones', Icons.smartphone_rounded, [
    PurchasePreset('iPhone 18 Pro 256GB', 94990),
    PurchasePreset('iPhone 18 Pro Max 256GB', 99990),
    PurchasePreset('Mid-range Android phone', 15000),
    PurchasePreset('Budget phone', 7000),
  ]),
  PresetCategory('Computers', Icons.laptop_mac_rounded, [
    PurchasePreset('Laptop', 35000),
    PurchasePreset('Gaming laptop', 70000),
    PurchasePreset('Tablet', 20000),
  ]),
  PresetCategory('Appliances', Icons.kitchen_rounded, [
    PurchasePreset('Refrigerator', 20000),
    PurchasePreset('Washing machine', 12000),
    PurchasePreset('Inverter aircon 1HP', 28000),
    PurchasePreset('43-inch smart TV', 18000),
    PurchasePreset('Electric fan', 1500),
  ]),
  PresetCategory('Vehicles', Icons.two_wheeler_rounded, [
    PurchasePreset('Motorcycle 125cc', 80000),
    PurchasePreset('E-bike', 30000),
    PurchasePreset('Bicycle', 8000),
  ]),
  PresetCategory('Personal', Icons.shopping_bag_outlined, [
    PurchasePreset('Shoes', 3500),
    PurchasePreset('Concert ticket', 6000),
    PurchasePreset('Local trip', 15000),
    PurchasePreset('School supplies', 2000),
  ]),
];
