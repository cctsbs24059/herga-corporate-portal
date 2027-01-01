# frozen_string_literal: true

class CreateCorporateAnnouncements < ActiveRecord::Migration[8.1]
  def change
    create_table :corporate_announcements do |t|
      t.string :title, null: false, limit: 150
      t.text :body, null: false
      t.string :category, null: false
      t.string :priority, null: false, default: "Normal"
      t.string :audience, null: false, default: "everyone"
      t.boolean :requires_acknowledgement, null: false, default: false
      t.datetime :published_at
      t.datetime :expires_at
      t.datetime :archived_at
      t.integer :lock_version, default: 0, null: false
      t.timestamps
      t.index [ :archived_at, :audience, :published_at ], name: "idx_ca_visibility"
      t.check_constraint "expires_at IS NULL OR published_at IS NULL OR expires_at > published_at",
        name: "chk_ca_window"
      t.check_constraint "priority IN ('Normal','Important','Urgent','Critical')", name: "chk_ca_priority"
    end

    create_table :corporate_announcement_events do |t|
      t.references :corporate_announcement, null: false, foreign_key: true, index: false
      t.references :actor, null: false, foreign_key: { to_table: :users }
      t.integer :revision, null: false
      t.string :action, null: false
      t.jsonb :snapshot, null: false
      t.datetime :created_at, null: false
      t.index [ :corporate_announcement_id, :revision ], unique: true, name: "idx_ca_event_revision"
    end

    create_table :corporate_announcement_receipts do |t|
      t.references :corporate_announcement, null: false, foreign_key: true, index: false
      t.references :user, null: false, foreign_key: true
      t.integer :revision, null: false
      t.datetime :created_at, null: false
      t.index [ :corporate_announcement_id, :revision, :user_id ], unique: true, name: "idx_ca_receipt"
    end
  end
end
