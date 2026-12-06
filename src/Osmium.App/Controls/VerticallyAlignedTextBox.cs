using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Data;

namespace Osmium.App.Controls;

public sealed class VerticallyAlignedTextBox : TextBox
{
    public VerticallyAlignedTextBox()
    {
        DefaultStyleKey = typeof(TextBox);
    }

    protected override void OnApplyTemplate()
    {
        base.OnApplyTemplate();

        // The stock template does not bind vertical alignment for these parts.
        BindVerticalContentAlignment("ContentElement");
        BindVerticalContentAlignment("PlaceholderTextContentPresenter");
    }

    private void BindVerticalContentAlignment(string name)
    {
        if (GetTemplateChild(name) is FrameworkElement element)
        {
            element.SetBinding(VerticalAlignmentProperty, new Binding
            {
                Source = this,
                Path = new PropertyPath(nameof(VerticalContentAlignment))
            });
        }
    }
}
