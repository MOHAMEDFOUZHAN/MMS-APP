import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mms_app/core/constants/factory_constants.dart';
import 'package:mms_app/core/services/department_storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Transfer Department Tests', () {
    test('1. FactoryConstants.departments excludes Store Bay and includes Spices, Varkey, Oil', () {
      final depts = FactoryConstants.departments;
      expect(depts.contains('Store Bay'), isFalse);
      expect(depts.contains('Storage Bay'), isFalse);
      expect(depts.contains('Spices'), isTrue);
      expect(depts.contains('Varkey'), isTrue);
      expect(depts.contains('Oil'), isTrue);
    });

    test('2. DepartmentStorageService persists newly entered departments', () async {
      await DepartmentStorageService.saveDepartment('Bakery');
      await DepartmentStorageService.saveDepartment('Cold Storage');

      final allDepts = await DepartmentStorageService.getAllDepartments();
      expect(allDepts.contains('Bakery'), isTrue);
      expect(allDepts.contains('Cold Storage'), isTrue);
      expect(allDepts.contains('Store Bay'), isFalse);
      expect(allDepts.contains('Spices'), isTrue);
      expect(allDepts.contains('Varkey'), isTrue);
      expect(allDepts.contains('Oil'), isTrue);
    });

    test('3. DepartmentStorageService strictly filters out Store Bay and Storage Bay', () async {
      await DepartmentStorageService.saveDepartment('Store Bay');
      await DepartmentStorageService.saveDepartment('Storage Bay');

      final allDepts = await DepartmentStorageService.getAllDepartments();
      expect(allDepts.contains('Store Bay'), isFalse);
      expect(allDepts.contains('Storage Bay'), isFalse);
    });
  });
}
