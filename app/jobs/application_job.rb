class ApplicationJob < ActiveJob::Base
  retry_on ActiveRecord::Deadlocked
  discard_on ActiveJob::DeserializationError
  queue_as :low_priority # default queue

  rescue_from(StandardError) do |error|
    PostHog.capture_exception(error, Current.user&.posthog_distinct_id, {
      job_class: self.class.name,
      queue_name: queue_name,
      arguments_count: arguments.size
    })
    raise error
  end
end
