import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sunvine_scanner/core/logging/app_logger.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';
import 'package:sunvine_scanner/data/models/party_model.dart';
import 'package:sunvine_scanner/features/party/state/party_state.dart';

class PartyCubit extends Cubit<PartyState> {
  final SupabaseService _supabaseService;

  PartyCubit(this._supabaseService) : super(PartyInitial());

  Future<void> loadParties(String type) async {
    emit(PartyLoading());
    try {
      final list = await _supabaseService.getParties(type);
      if (!isClosed) emit(PartyLoaded(list));
    } catch (e) {
      AppLogger.record(LogEvent.partyLoad, LogCategory.database, LogOutcome.failed, level: LogLevel.error, error: e);
      if (!isClosed) emit(PartyError(e.toString()));
    }
  }

  Future<PartyModel?> addParty({
    required String name,
    required String type,
    String? phone,
    String? city,
  }) async {
    try {
      final added = await _supabaseService.addParty(
        name: name,
        type: type,
        phone: phone,
        city: city,
      );
      if (state is PartyLoaded) {
        final current = (state as PartyLoaded).parties;
        emit(PartyLoaded([added, ...current]));
      }
      return added;
    } catch (e) {
      AppLogger.record(LogEvent.partySave, LogCategory.database, LogOutcome.failed, level: LogLevel.error, error: e);
      emit(PartyError(e.toString()));
      return null;
    }
  }
}
