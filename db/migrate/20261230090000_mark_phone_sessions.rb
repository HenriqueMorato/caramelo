class MarkPhoneSessions < ActiveRecord::Migration[8.1]
  def change
    add_column :sessions, :phone, :boolean, null: false, default: false
  end
end
