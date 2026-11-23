import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/supabase_config.dart';
import '../constants/factory_constants.dart';
import '../utils/text_standardizer.dart';

/// Service responsible for managing dynamic and persistent transfer departments.
/// Keeps default factory departments, remembers newly entered departments locally,
/// loads departments from existing transfers, and ensures obsolete departments like
/// 'Store Bay' are strictly excluded.
class DepartmentStorageService {
  DepartmentStorageService._();

  static const String _storageKey = 'custom_transfer_departments_list';

  /// Get the list of all available departments:
  /// 1. FactoryConstants.departments (Tea, Chocolate, Kitchen, General, Packaging, Spices, Varkey, Oil, etc.)
  /// 2. Locally saved custom departments from SharedPreferences
  /// 3. Distinct departments from existing transfers in Supabase (if online)
  /// Strictly excludes 'Store Bay' and 'Storage Bay'.
  static Future<List<String>> getAllDepartments() async {
    final Map<String, String> deptMap = {}; // lowercase key -> display name

    // 1. Add factory constant departments (excluding Store Bay)
    for (final d in FactoryConstants.departments) {
      final trimmed = d.trim();
      if (_isStoreBay(trimmed)) continue;
      if (trimmed.isNotEmpty) {
        deptMap[trimmed.toLowerCase()] = trimmed;
      }
    }

    // 2. Add local SharedPreferences custom departments
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedList = prefs.getStringList(_storageKey) ?? [];
      for (final s in savedList) {
        final trimmed = s.trim();
        if (_isStoreBay(trimmed)) continue;
        if (trimmed.isNotEmpty && !deptMap.containsKey(trimmed.toLowerCase())) {
          deptMap[trimmed.toLowerCase()] = _toTitleCase(trimmed);
        }
      }
    } catch (e) {
      debugPrint('DepartmentStorageService: Error loading custom departments from prefs: $e');
    }

    // 3. Add distinct departments from existing transfers in Supabase
    if (SupabaseConfig.isInitialized) {
      try {
        final response = await SupabaseConfig.client
            .from('transfers')
            .select('department')
            .limit(200);
        for (final row in (response as List<dynamic>)) {
          final d = row['department']?.toString().trim() ?? '';
          if (_isStoreBay(d)) continue;
          if (d.isNotEmpty && !deptMap.containsKey(d.toLowerCase())) {
            deptMap[d.toLowerCase()] = _toTitleCase(d);
          }
        }
      } catch (e) {
        debugPrint('DepartmentStorageService: Error loading departments from Supabase (offline or network): $e');
      }
    }

    return deptMap.values.toList();
  }

  /// Saves a newly entered department to local storage so it will appear in dropdowns next time.
  static Future<void> saveDepartment(String department) async {
    final cleaned = TextStandardizer.collapseSpaces(department);
    if (cleaned.isEmpty || _isStoreBay(cleaned)) return;

    try {
      final prefs = await SharedPreferences.getInstance();
      final savedList = prefs.getStringList(_storageKey) ?? [];
      final formatted = _toTitleCase(cleaned);

      final existsInSaved = savedList.any((d) => d.trim().toLowerCase() == cleaned.toLowerCase());
      final existsInConsts = FactoryConstants.departments.any((d) => d.trim().toLowerCase() == cleaned.toLowerCase());

      if (!existsInSaved && !existsInConsts) {
        savedList.add(formatted);
        await prefs.setStringList(_storageKey, savedList);
        debugPrint('DepartmentStorageService: Saved new department: $formatted');
      }
    } catch (e) {
      debugPrint('DepartmentStorageService: Error saving department: $e');
    }
  }

  /// Checks if a department string matches obsolete 'Store Bay' or 'Storage Bay'.
  static bool _isStoreBay(String dept) {
    final lower = dept.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    return lower == 'storebay' || lower == 'storagebay' || lower == 'stoatrebay';
  }

  /// Capitalizes the first letter of each word cleanly.
  static String _toTitleCase(String text) {
    if (text.isEmpty) return text;
    return text.split(' ').map((word) {
      if (word.isEmpty) return word;
      if (word.length == 1) return word.toUpperCase();
      return word[0].toUpperCase() + word.substring(1).toLowerCase();
    }).join(' ');
  }
}
