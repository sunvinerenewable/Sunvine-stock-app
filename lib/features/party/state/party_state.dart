import 'package:equatable/equatable.dart';
import 'package:sunvine_scanner/data/models/party_model.dart';

abstract class PartyState extends Equatable {
  const PartyState();

  @override
  List<Object?> get props => [];
}

class PartyInitial extends PartyState {}
class PartyLoading extends PartyState {}

class PartyLoaded extends PartyState {
  final List<PartyModel> parties;
  const PartyLoaded(this.parties);

  @override
  List<Object?> get props => [parties];
}

class PartyError extends PartyState {
  final String message;
  const PartyError(this.message);

  @override
  List<Object?> get props => [message];
}
