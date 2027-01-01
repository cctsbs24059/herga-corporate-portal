# frozen_string_literal: true

class CorporateAnnouncementEvent < ApplicationRecord
  belongs_to :corporate_announcement
  belongs_to :actor, class_name: "User"

  def readonly?
    persisted? || super
  end
end
