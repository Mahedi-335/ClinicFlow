import 'package:clinicflow/app/clinicflow_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('role shell shows ClinicFlow and switches role', (tester) async {
    await tester.pumpWidget(const ClinicFlowApp());
    await tester.pumpAndSettle();

    expect(find.text('ClinicFlow'), findsOneWidget);
    expect(find.text('Today at the clinic'), findsOneWidget);

    await tester.tap(find.text('Receptionist'));
    await tester.pumpAndSettle();
    expect(find.text('Registration, appointments, queue'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.confirmation_number_outlined).last);
    await tester.pumpAndSettle();
    expect(find.text('Next token A-017'), findsOneWidget);
  });
}
