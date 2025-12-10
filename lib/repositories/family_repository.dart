import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/config.dart';

class FamilyRepository {
  final FirebaseFirestore _firestore;

  FamilyRepository(this._firestore);

  /// Stream family members of the given user (head or member)
  Stream<QuerySnapshot<Map<String, dynamic>>> getFamilyMembers({
    required String uid,
    required String role,
    String? familyOf,
  }) {
    // If user is Head of Family → query all members linked to them
    if (role == AppRoles.headOfFamily) {
      return _firestore
          .collection("usersFM")
          .where("familyOf", isEqualTo: uid)
          .snapshots();
    }

    // If user is Family Member and already linked → query their head’s family
    if (role == AppRoles.familyMember && familyOf != null) {
      return _firestore
          .collection("usersFM")
          .where("familyOf", isEqualTo: familyOf)
          .snapshots();
    }

    // If not linked yet → return empty stream
    return const Stream<QuerySnapshot<Map<String, dynamic>>>.empty();
  }

  /// Invite a new family member (stored in subcollection under head)
  Future<void> inviteFamilyMember(String familyHeadUid, String email) async {
    final normalizedEmail = email.trim().toLowerCase();

    final inviteRef = FirebaseFirestore.instance
        .collection("invitationFM")
        .doc("${familyHeadUid}_$normalizedEmail");

    await inviteRef.set({
      "familyHeadUid": familyHeadUid,
      "emailTo": normalizedEmail,
      "status": "pending",
      "createdAt": FieldValue.serverTimestamp(),
    });
  }
}