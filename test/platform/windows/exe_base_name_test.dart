import 'package:flutter_test/flutter_test.dart';
import 'package:myuse/platform/windows/foreground_probe.dart';

void main() {
  test('exeBaseName handles backslash, slash and bare names', () {
    expect(
      exeBaseName(r'C:\Program Files\Google\Chrome\Application\chrome.exe'),
      'chrome.exe',
    );
    expect(exeBaseName('C:/Program Files/App/app.exe'), 'app.exe');
    expect(exeBaseName('notepad.exe'), 'notepad.exe');
  });
}
