import 'package:plc_core/plc_core.dart';

/// The program of a new project: no rungs and a rack with only the CPU (no analog modules).
Program blankProgram() => Program(const [], chassis: ChassisConfig.blank());
