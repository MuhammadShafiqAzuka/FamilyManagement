import 'package:family_management/utils/config.dart';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import '../../providers/auth_provider.dart';
import '../../providers/family_provider.dart';
import '../../repositories/family_repository.dart';

class FamilyMembersScreen extends ConsumerWidget {
  const FamilyMembersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentUser = ref.watch(authRepositoryProvider).currentUser;
    if (currentUser == null) {
      return const Scaffold(
        body: Center(child: Text("Not logged in")),
      );
    }

    final familyRepo = ref.watch(familyRepositoryProvider);

    // 🔹 Stream the user document to get role + familyOf
    final userDocStream = FirebaseFirestore.instance
        .collection("usersFM")
        .doc(currentUser.uid)
        .snapshots();

    return StreamBuilder<DocumentSnapshot>(
      stream: userDocStream,
      builder: (context, userSnapshot) {
        if (userSnapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (userSnapshot.hasError || !userSnapshot.hasData || !userSnapshot.data!.exists) {
          return const Scaffold(
            body: Center(child: Text("Error loading user info")),
          );
        }

        final userData = userSnapshot.data!.data() as Map<String, dynamic>;
        final role = userData["role"] ?? AppRoles.familyMember;
        final familyOf = userData["familyOf"];

        return Scaffold(
          appBar: AppBar(
            title: const Text(AppRoles.familyMember),
            actions: [
              if (role == AppRoles.headOfFamily)
                IconButton(
                  icon: const Icon(Icons.add),
                  onPressed: () => _showInviteDialog(
                    context,
                    familyRepo,
                    currentUser.uid,
                  ),
                ),
            ],
          ),
          body: Column(
            children: [
              // 🔹 Invite Alert for familyMember (not yet accepted)
              if (role == AppRoles.familyMember && familyOf == null)
                StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance
                      .collection("invitationFM")
                      .where("emailTo", isEqualTo: currentUser.email)
                      .where("status", isEqualTo: "pending")
                      .snapshots(),
                  builder: (context, inviteSnapshot) {
                    if (!inviteSnapshot.hasData || inviteSnapshot.data!.docs.isEmpty) {
                      return const SizedBox.shrink(); // no invites
                    }

                    final inviteDoc = inviteSnapshot.data!.docs.first;
                    final inviteData = inviteDoc.data() as Map<String, dynamic>;
                    final familyHeadUid = inviteData["familyHeadUid"];

                    return FutureBuilder<DocumentSnapshot>(
                      future: FirebaseFirestore.instance
                          .collection("usersFM")
                          .doc(familyHeadUid)
                          .get(),
                      builder: (context, headSnapshot) {
                        if (headSnapshot.connectionState == ConnectionState.waiting) {
                          return const Padding(
                            padding: EdgeInsets.all(16),
                            child: LinearProgressIndicator(),
                          );
                        }

                        if (!headSnapshot.hasData || !headSnapshot.data!.exists) {
                          return const Card(
                            margin: EdgeInsets.all(16),
                            child: ListTile(
                              leading: Icon(Icons.error, color: Colors.red),
                              title: Text("Invitation found"),
                              subtitle: Text("But head info not available"),
                            ),
                          );
                        }

                        final headData =
                        headSnapshot.data!.data() as Map<String, dynamic>;
                        final headEmail = headData["email"] ?? "Unknown email";

                        return Card(
                          margin: const EdgeInsets.all(16),
                          color: Colors.amber.shade100,
                          child: ListTile(
                            leading: const Icon(Icons.mail_outline),
                            title: const Text("You have been invited to join a family"),
                            subtitle: Text("Head: $headEmail"),
                            trailing: Wrap(
                              spacing: 8,
                              children: [
                                TextButton(
                                  onPressed: () async {
                                    // ✅ Accept → update invite + update familyOf
                                    await inviteDoc.reference.update({
                                      "status": "accepted",
                                      "memberUid": currentUser.uid,
                                      "acceptedAt": FieldValue.serverTimestamp(),
                                    });

                                    await FirebaseFirestore.instance
                                        .collection("usersFM")
                                        .doc(currentUser.uid)
                                        .set({
                                      "familyOf": familyHeadUid,
                                    }, SetOptions(merge: true));
                                  },
                                  child: const Text("Accept"),
                                ),
                                TextButton(
                                  onPressed: () async {
                                    // ❌ Decline
                                    await inviteDoc.reference.update({
                                      "status": "declined",
                                      "declinedAt": FieldValue.serverTimestamp(),
                                    });
                                  },
                                  child: const Text("Decline"),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),

              // 🔹 Show current head of family if already linked
              if (role == AppRoles.familyMember && familyOf != null)
                FutureBuilder<DocumentSnapshot>(
                  future: FirebaseFirestore.instance
                      .collection("usersFM")
                      .doc(familyOf)
                      .get(),
                  builder: (context, headSnapshot) {
                    if (headSnapshot.connectionState == ConnectionState.waiting) {
                      return const Padding(
                        padding: EdgeInsets.all(16),
                        child: LinearProgressIndicator(),
                      );
                    }

                    if (!headSnapshot.hasData || !headSnapshot.data!.exists) {
                      return const Card(
                        margin: EdgeInsets.all(16),
                        child: ListTile(
                          leading: Icon(Icons.error, color: Colors.red),
                          title: Text("Head of family info not available"),
                        ),
                      );
                    }

                    final headData = headSnapshot.data!.data() as Map<String, dynamic>;
                    final headEmail = headData["email"] ?? "Unknown email";
                    return Card(
                      margin: const EdgeInsets.all(16),
                      color: Colors.green.shade100,
                      child: ListTile(
                        leading: const Icon(Icons.family_restroom),
                        title: const Text("Your Head of Family"),
                        subtitle: Text(headEmail),
                      ),
                    );
                  },
                ),

              // 🔹 Existing family member list
              Expanded(
                child: StreamBuilder<QuerySnapshot>(
                  stream: familyRepo.getFamilyMembers(
                    uid: currentUser.uid,
                    role: role,
                    familyOf: familyOf,
                  ),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError) {
                      return Center(child: Text("Error: ${snapshot.error}"));
                    }

                    final docs = snapshot.data?.docs ?? [];
                    if (docs.isEmpty) {
                      return const Center(child: Text("No family members yet"));
                    }

                    return ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: docs.length,
                      separatorBuilder: (_, __) => const Divider(),
                      itemBuilder: (context, index) {
                        final member = docs[index].data() as Map<String, dynamic>;
                        final email = member["email"] ?? "Unknown";

                        return ListTile(
                          leading: const Icon(Icons.person),
                          title: Text(email),
                          subtitle: Text(AppRoles.familyMember),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showInviteDialog(BuildContext context, FamilyRepository repo, String familyHeadUid) {
    final emailController = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Invite Family Member"),
        content: TextField(
          controller: emailController,
          decoration: const InputDecoration(
            labelText: "Email",
            prefixIcon: Icon(Icons.email_outlined),
            border: OutlineInputBorder(),
          ),
          keyboardType: TextInputType.emailAddress,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("Cancel"),
          ),
          ElevatedButton(
            onPressed: () async {
              final email = emailController.text.trim();
              if (email.isEmpty) return;

              await repo.inviteFamilyMember(familyHeadUid, email);

              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text("Invitation saved for $email")),
              );
            },
            child: const Text("Invite"),
          ),
        ],
      ),
    );
  }
}