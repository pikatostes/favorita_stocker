/// Local de hostelería al que pertenece la cuenta (`my_establishments`).
class Establishment {
  final int id;
  final String name;
  final bool isAdmin;
  final bool isOwner;

  /// Es el establecimiento que se está usando ahora.
  final bool isCurrent;

  /// Código para que otra persona se una. Solo lo reciben los administradores.
  final String? joinCode;

  const Establishment({
    required this.id,
    required this.name,
    this.isAdmin = false,
    this.isOwner = false,
    this.isCurrent = false,
    this.joinCode,
  });

  factory Establishment.fromRow(Map<String, Object?> row) => Establishment(
        id: row['id'] as int,
        name: row['name'] as String,
        isAdmin: row['role'] == 'admin',
        isOwner: row['is_owner'] == true,
        isCurrent: row['is_current'] == true,
        joinCode: row['join_code'] as String?,
      );

  String get roleLabel => isOwner
      ? 'Dueño'
      : isAdmin
          ? 'Administrador'
          : 'Equipo';
}
