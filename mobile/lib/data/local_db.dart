import 'dart:async';
import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

enum ChatKind { direct, group, broadcast }

/// Delivery state of an outgoing message. Incoming messages are always [sent].
/// The server only reports "stored" (SENT); it has no delivered or read receipts.
enum MessageStatus { sending, sent, failed, unreadable }

class Chat {
  const Chat({
    required this.id,
    required this.kind,
    required this.title,
    this.members = const [],
    this.lastBody,
    this.lastTs = 0,
    this.unread = 0,
  });

  /// `u:username`, `g:groupId` or `b:*`.
  final String id;
  final ChatKind kind;
  final String title;
  final List<String> members;
  final String? lastBody;
  final int lastTs;
  final int unread;

  static const broadcastId = 'b:*';
  static String directId(String user) => 'u:$user';
  static String groupId(int id) => 'g:$id';
}

class StoredMessage {
  const StoredMessage({
    required this.id,
    required this.chatId,
    required this.sender,
    required this.body,
    required this.ts,
    required this.outgoing,
    required this.status,
  });

  final String id;
  final String chatId;
  final String sender;
  final String body;
  final int ts;
  final bool outgoing;
  final MessageStatus status;
}

/// Per-server, per-user SQLite history. The server never returns delivered messages again, so this is the only copy.
class LocalDb {
  LocalDb._(this._db);

  final Database _db;
  final _changes = StreamController<void>.broadcast();

  /// Fires after every write; listeners re-query.
  Stream<void> get changes => _changes.stream;

  /// [scope] is the server's id; the empty scope keeps the file name used before there were several servers.
  static Future<LocalDb> open(String username, {String scope = '', String? directory}) async {
    final dir = directory ?? await getDatabasesPath();
    final db = await openDatabase(
      p.join(dir, scope.isEmpty ? 'securechat_$username.db' : 'securechat_${scope}_$username.db'),
      version: 1,
      onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE chats(
            id TEXT PRIMARY KEY, kind INTEGER NOT NULL, title TEXT NOT NULL,
            members TEXT NOT NULL DEFAULT '[]', last_body TEXT, last_ts INTEGER NOT NULL DEFAULT 0,
            unread INTEGER NOT NULL DEFAULT 0)''');
        await db.execute('''
          CREATE TABLE messages(
            id TEXT PRIMARY KEY, chat_id TEXT NOT NULL, sender TEXT NOT NULL, body TEXT NOT NULL,
            ts INTEGER NOT NULL, outgoing INTEGER NOT NULL, status INTEGER NOT NULL)''');
        await db.execute('CREATE INDEX messages_chat ON messages(chat_id, ts)');
      },
    );
    return LocalDb._(db);
  }

  Future<void> close() async {
    await _db.close();
    await _changes.close();
  }

  Future<void> upsertChat(String id, ChatKind kind, String title, {List<String>? members}) async {
    final inserted = await _db.insert(
      'chats',
      {
        'id': id,
        'kind': kind.index,
        'title': title,
        'members': jsonEncode(members ?? const <String>[]),
        // A new chat goes to the top of the list until it has messages, as on WhatsApp.
        'last_ts': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    if (inserted == 0) {
      await _db.update(
        'chats',
        {'title': title, if (members != null) 'members': jsonEncode(members)},
        where: 'id = ?',
        whereArgs: [id],
      );
    }
    _changes.add(null);
  }

  Future<List<Chat>> chats() async {
    final rows = await _db.query('chats', orderBy: 'last_ts DESC, title COLLATE NOCASE');
    return rows
        .map((r) => Chat(
              id: r['id'] as String,
              kind: ChatKind.values[r['kind'] as int],
              title: r['title'] as String,
              members: (jsonDecode(r['members'] as String) as List).cast<String>(),
              lastBody: r['last_body'] as String?,
              lastTs: r['last_ts'] as int,
              unread: r['unread'] as int,
            ))
        .toList();
  }

  Future<Chat?> chat(String id) async => (await chats()).where((c) => c.id == id).firstOrNull;

  /// Returns false when a message with this id is already stored (the server may deliver twice).
  Future<bool> insertMessage(StoredMessage m, {required bool countUnread}) async {
    final inserted = await _db.insert(
      'messages',
      {
        'id': m.id,
        'chat_id': m.chatId,
        'sender': m.sender,
        'body': m.body,
        'ts': m.ts,
        'outgoing': m.outgoing ? 1 : 0,
        'status': m.status.index,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    if (inserted == 0) return false;

    // Offline messages can arrive out of order; only a newer message becomes the list preview.
    // The first message always does, even if it is older than the moment the chat was created.
    await _db.rawUpdate(
      'UPDATE chats SET last_body = ?, last_ts = ? WHERE id = ? AND (last_body IS NULL OR last_ts <= ?)',
      [m.body, m.ts, m.chatId, m.ts],
    );
    if (countUnread) {
      await _db.rawUpdate('UPDATE chats SET unread = unread + 1 WHERE id = ?', [m.chatId]);
    }
    _changes.add(null);
    return true;
  }

  Future<void> setStatus(String messageId, MessageStatus status) async {
    await _db.update('messages', {'status': status.index}, where: 'id = ?', whereArgs: [messageId]);
    _changes.add(null);
  }

  Future<List<StoredMessage>> messages(String chatId) async {
    final rows = await _db.query('messages', where: 'chat_id = ?', whereArgs: [chatId], orderBy: 'ts, rowid');
    return rows
        .map((r) => StoredMessage(
              id: r['id'] as String,
              chatId: r['chat_id'] as String,
              sender: r['sender'] as String,
              body: r['body'] as String,
              ts: r['ts'] as int,
              outgoing: (r['outgoing'] as int) == 1,
              status: MessageStatus.values[r['status'] as int],
            ))
        .toList();
  }

  /// Unread messages over all chats, for the badge on the server's icon.
  Future<int> unreadTotal() async =>
      Sqflite.firstIntValue(await _db.rawQuery('SELECT COALESCE(SUM(unread), 0) FROM chats')) ?? 0;

  Future<void> markRead(String chatId) async {
    // Only notify when something changed: an open chat calls this on every change it sees.
    final changed = await _db.update('chats', {'unread': 0}, where: 'id = ? AND unread > 0', whereArgs: [chatId]);
    if (changed > 0) _changes.add(null);
  }
}
