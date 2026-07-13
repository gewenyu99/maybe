class SubscriptionsController < ApplicationController
  # Disables subscriptions for self hosted instances
  guard_feature if: -> { self_hosted? }

  # Upgrade page for unsubscribed users
  def upgrade
    if Current.family.subscription&.active?
      redirect_to root_path, notice: "You are already subscribed."
    else
      @plan = params[:plan] || "annual"
      render layout: "onboardings"
    end
  end

  def new
    PostHog.capture(
      distinct_id: Current.user.posthog_distinct_id,
      event: "subscription_checkout_started",
      properties: {
        plan: params[:plan].presence || "annual",
        family_id: Current.family.id,
        billing_email_present: Current.family.billing_email.present?
      }
    )

    checkout_session = stripe.create_checkout_session(
      plan: params[:plan],
      family_id: Current.family.id,
      family_email: Current.family.billing_email,
      success_url: success_subscription_url + "?session_id={CHECKOUT_SESSION_ID}",
      cancel_url: upgrade_subscription_url
    )

    Current.family.update!(stripe_customer_id: checkout_session.customer_id)

    redirect_to checkout_session.url, allow_other_host: true, status: :see_other
  end

  # Only used for managing our "offline" trials.  Paid subscriptions are handled in success callback of checkout session
  def create
    if Current.family.can_start_trial?
      Current.family.start_trial_subscription!

      PostHog.capture(
        distinct_id: Current.user.posthog_distinct_id,
        event: "trial_started",
        properties: {
          family_id: Current.family.id,
          trial_ends_on: Current.family.subscription&.trial_ends_at&.to_date&.iso8601
        }
      )

      redirect_to root_path, notice: "Welcome to Maybe!"
    else
      redirect_to root_path, alert: "You have already started or completed a trial. Please upgrade to continue."
    end
  end

  def show
    portal_session_url = stripe.create_billing_portal_session_url(
      customer_id: Current.family.stripe_customer_id,
      return_url: settings_billing_url
    )

    redirect_to portal_session_url, allow_other_host: true, status: :see_other
  end

  # Stripe redirects here after a successful checkout session and passes the session ID in the URL
  def success
    checkout_result = stripe.get_checkout_result(params[:session_id])

    if checkout_result.success?
      Current.family.start_subscription!(checkout_result.subscription_id)

      PostHog.capture(
        distinct_id: Current.user.posthog_distinct_id,
        event: "subscription_activated",
        properties: {
          family_id: Current.family.id,
          subscription_id: checkout_result.subscription_id,
          checkout_session_id: params[:session_id]
        }
      )

      redirect_to root_path, notice: "Welcome to Maybe!  Your subscription has been created."
    else
      redirect_to root_path, alert: "Something went wrong processing your subscription. Please contact us to get this fixed."
    end
  end

  private
    def stripe
      @stripe ||= Provider::Registry.get_provider(:stripe)
    end
end
