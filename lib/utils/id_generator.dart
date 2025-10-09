/// Gera um ID único baseado no timestamp atual em milissegundos.
/// Útil para garantir que cada nova entidade tenha um ID único e sequencial no tempo.
class IdGenerator {
  static int generate() {
    return DateTime.now().millisecondsSinceEpoch;
  }
}
