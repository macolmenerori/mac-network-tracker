import GRDB

enum UsageSchema {
  /// Never edit a migration after it has been released. Add a new one.
  static var migrator: DatabaseMigrator {
    var migrator = DatabaseMigrator()
    migrator.registerMigration("v1") { db in
      try db.execute(
        sql: """
          CREATE TABLE process (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            identity_key TEXT NOT NULL UNIQUE,
            process_name TEXT NOT NULL,
            executable_path TEXT,
            app_bundle_id TEXT,
            app_name TEXT,
            app_path TEXT
          );

          CREATE TABLE usage_hourly (
            process_id INTEGER NOT NULL REFERENCES process(id),
            hour_start INTEGER NOT NULL,           -- Unix seconds, start of the local hour
            bytes_in INTEGER NOT NULL DEFAULT 0,
            bytes_out INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY (process_id, hour_start)
          ) WITHOUT ROWID;

          CREATE INDEX usage_hourly_by_hour ON usage_hourly(hour_start);
          """)
    }
    return migrator
  }
}
