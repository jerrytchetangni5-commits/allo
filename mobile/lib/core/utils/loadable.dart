import 'package:flutter/foundation.dart';

import 'package:allo/core/errors/app_failure.dart';

enum LoadStatus { loading, data, error }

/// Résultat d'un chargement avec trois états explicites (chargement, données,
/// erreur), indépendant de la version de Riverpod.
@immutable
class Loadable<T> {
  const Loadable._(this.status, this.data, this.failure);

  const Loadable.loading() : this._(LoadStatus.loading, null, null);

  const Loadable.data(T value) : this._(LoadStatus.data, value, null);

  const Loadable.error(AppFailure failure)
      : this._(LoadStatus.error, null, failure);

  final LoadStatus status;
  final T? data;
  final AppFailure? failure;

  bool get isLoading => status == LoadStatus.loading;
  bool get hasData => status == LoadStatus.data;
  bool get hasError => status == LoadStatus.error;
}
