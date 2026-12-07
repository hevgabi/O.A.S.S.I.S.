enum AppUserRole { student, admin }

enum AccountStatus { provisioned, active, disabled }

class AppUser {
  const AppUser({
    required this.id,
    required this.email,
    required this.role,
    required this.status,
    this.studentId,
  });

  final String id;
  final String email;
  final AppUserRole role;
  final AccountStatus status;
  final String? studentId;

  bool get isActive => status == AccountStatus.active;
}
